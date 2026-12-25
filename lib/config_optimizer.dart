import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_v2ray/flutter_v2ray.dart';

class ConfigOptimizer {
  static final List<String> _cfCandidates = [
    '162.159.135.42',
    '104.17.148.22',
    '141.101.120.15',
    '104.19.222.79',
    '104.16.132.229',
    '104.18.2.161',
    '104.21.48.84',
    '172.67.182.41',
    '172.64.155.12',
    '188.114.96.3',
    '188.114.97.3',
    '104.24.11.95',
  ];

  static String? _cachedBestIp;
  static DateTime? _cacheTime;

  static Future<int> _probeCfIp(String ip) async {
    final sw = Stopwatch()..start();
    SecureSocket? sock;
    try {
      sock = await SecureSocket.connect(
        ip,
        443,
        onBadCertificate: (_) => true,
        timeout: const Duration(milliseconds: 1100),
      );
      sock.write(
        'GET /__down?bytes=10240 HTTP/1.1\r\nHost: speed.cloudflare.com\r\nConnection: close\r\n\r\n',
      );
      await sock.flush().timeout(const Duration(milliseconds: 800));
      final chunk = await sock.first.timeout(const Duration(milliseconds: 1100));
      final text = utf8.decode(chunk, allowMalformed: true);
      if (text.contains('200 OK')) {
        return sw.elapsedMilliseconds;
      }
    } catch (_) {} finally {
      try {
        sock?.destroy();
      } catch (_) {}
    }
    return -1;
  }

  static Future<String?> findBestCloudflareIp() async {
    if (_cachedBestIp != null &&
        _cacheTime != null &&
        DateTime.now().difference(_cacheTime!).inMinutes < 10) {
      return _cachedBestIp;
    }
    final results = await Future.wait(_cfCandidates.map((ip) async {
      final ms = await _probeCfIp(ip);
      return MapEntry(ip, ms);
    }));
    final valid = results.where((e) => e.value > 0).toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    if (valid.isNotEmpty) {
      _cachedBestIp = valid.first.key;
      _cacheTime = DateTime.now();
      return _cachedBestIp;
    }
    return null;
  }

  static bool _isDomain(String value) {
    final v = value.trim();
    if (v.isEmpty || !v.contains('.')) return false;
    return RegExp(r'[a-zA-Z]').hasMatch(v);
  }

  static String optimizeConfig(String rawLink, {String? cleanCfIp}) {
    final baseJson = FlutterV2ray.parseFromURL(rawLink).getFullConfiguration();
    try {
      final Map<String, dynamic> cfg =
          Map<String, dynamic>.from(json.decode(baseJson));
      final outbounds = (cfg['outbounds'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          [];
      if (outbounds.isEmpty) return baseJson;

      final primary = outbounds[0];
      primary['tag'] = 'proxy';
      final stream = Map<String, dynamic>.from(
          (primary['streamSettings'] as Map?) ?? {});
      final net = (stream['network'] ?? 'tcp').toString().toLowerCase();
      final sec = (stream['security'] ?? 'none').toString().toLowerCase();

      if (cleanCfIp != null &&
          cleanCfIp.isNotEmpty &&
          (net == 'ws' || net == 'grpc' || net == 'xhttp')) {
        final settings =
            Map<String, dynamic>.from((primary['settings'] as Map?) ?? {});
        final vnext = (settings['vnext'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (vnext != null && vnext.isNotEmpty) {
          final origAddr = (vnext[0]['address'] ?? '').toString();
          String hostHeader = '';
          if (net == 'ws') {
            final ws = Map<String, dynamic>.from(
                (stream['wsSettings'] as Map?) ?? {});
            final headers = Map<String, dynamic>.from(
                (ws['headers'] as Map?) ?? {});
            hostHeader =
                (headers['Host'] ?? headers['host'] ?? '').toString();
            if (!_isDomain(hostHeader) && _isDomain(origAddr)) {
              hostHeader = origAddr;
            }
            if (_isDomain(hostHeader)) {
              headers['Host'] = hostHeader;
              ws['headers'] = headers;
              stream['wsSettings'] = ws;
            }
          }
          String sni = '';
          if (sec == 'tls') {
            final tls = Map<String, dynamic>.from(
                (stream['tlsSettings'] as Map?) ?? {});
            sni = (tls['serverName'] ?? '').toString();
            if (!_isDomain(sni)) {
              sni = _isDomain(hostHeader)
                  ? hostHeader
                  : (_isDomain(origAddr) ? origAddr : '');
            }
            if (_isDomain(sni)) {
              tls['serverName'] = sni;
            }
            if (net == 'ws') {
              tls['alpn'] = ['http/1.1'];
            }
            stream['tlsSettings'] = tls;
          }
          if (_isDomain(hostHeader) || _isDomain(sni)) {
            vnext[0]['address'] = cleanCfIp;
            settings['vnext'] = vnext;
            primary['settings'] = settings;
          }
        }
      }

      if (sec == 'tls' || sec == 'reality') {
        final sockopt =
            Map<String, dynamic>.from((stream['sockopt'] as Map?) ?? {});
        sockopt['dialerProxy'] = 'fragment';
        sockopt['tcpNoDelay'] = true;
        stream['sockopt'] = sockopt;
      }

      primary['streamSettings'] = stream;
      outbounds[0] = primary;

      final hasFragment = outbounds.any((o) => o['tag'] == 'fragment');
      if (!hasFragment) {
        outbounds.add({
          'tag': 'fragment',
          'protocol': 'freedom',
          'settings': {
            'domainStrategy': 'AsIs',
            'fragment': {
              'packets': 'tlshello',
              'length': '10-20',
              'interval': '10-20',
            },
          },
          'streamSettings': {
            'sockopt': {
              'tcpNoDelay': true,
              'tcpKeepAliveIdle': 100,
            },
          },
        });
      }
      if (!outbounds.any((o) => o['tag'] == 'direct')) {
        outbounds.add({
          'tag': 'direct',
          'protocol': 'freedom',
          'settings': {'domainStrategy': 'UseIPv4'},
        });
      }
      if (!outbounds.any((o) => o['tag'] == 'block')) {
        outbounds.add({
          'tag': 'block',
          'protocol': 'blackhole',
          'settings': {},
        });
      }

      cfg['outbounds'] = outbounds;
      cfg['dns'] = {
        'servers': ['1.1.1.1', '8.8.8.8', '223.5.5.5'],
        'queryStrategy': 'UseIPv4',
      };
      return json.encode(cfg);
    } catch (_) {
      return baseJson;
    }
  }
}
