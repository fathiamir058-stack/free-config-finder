import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_v2ray/flutter_v2ray.dart';

class TestedConfig {
  final String rawConfig;
  final String protocol;
  final String remark;
  final int avgPingMs;
  final int jitterMs;
  final bool tlsVerified;

  TestedConfig({
    required this.rawConfig,
    required this.protocol,
    required this.remark,
    required this.avgPingMs,
    required this.jitterMs,
    required this.tlsVerified,
  });
}

class ConfigTester {
  static String _extractRemark(String link, String proto) {
    try {
      if (link.startsWith('vmess://')) {
        final b64 = base64.normalize(link.substring(8).trim());
        final map = json.decode(utf8.decode(base64.decode(b64)));
        final ps = map['ps']?.toString() ?? '';
        if (ps.isNotEmpty) return ps;
      } else {
        final frag = Uri.parse(link).fragment;
        if (frag.isNotEmpty) return Uri.decodeComponent(frag);
      }
    } catch (_) {}
    return '$proto Server';
  }

  static String _hostPort(String link) {
    try {
      if (link.startsWith('vmess://')) {
        final b64 = base64.normalize(link.substring(8).trim());
        final map = json.decode(utf8.decode(base64.decode(b64)));
        return '${map['add']}:${map['port']}';
      }
      final u = Uri.parse(link);
      if (u.host.isNotEmpty && u.port > 0) return '${u.host}:${u.port}';
    } catch (_) {}
    return '';
  }

  static int _score(String link) {
    final l = link.toLowerCase();
    if (l.contains('reality')) return 3;
    if ((l.startsWith('vless://') || l.startsWith('trojan://')) &&
        (l.contains('ws') || l.contains('grpc') || l.contains(':443') || l.contains(':8443') || l.contains(':2053') || l.contains(':2083'))) {
      return 2;
    }
    return 1;
  }

  static Future<bool> _tcpOk(String hp) async {
    try {
      final p = hp.split(':');
      final s = await Socket.connect(p[0], int.parse(p[1]), timeout: const Duration(milliseconds: 750));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<TestedConfig>> testConfigs(
    List<String> rawConfigs, {
    required FlutterV2ray v2rayEngine,
    required Function(int checked, int total, int stable) onProgress,
    required Function(TestedConfig found) onServerFound,
  }) async {
    final List<TestedConfig> verified = [];
    final sorted = List<String>.from(rawConfigs)..sort((a, b) => _score(b).compareTo(_score(a)));

    final Map<String, int> seen = {};
    final List<String> pool = [];
    for (final link in sorted) {
      final hp = _hostPort(link);
      if (hp.isEmpty || (seen[hp] ?? 0) >= 2) continue;
      seen[hp] = (seen[hp] ?? 0) + 1;
      pool.add(link);
      if (pool.length >= 240) break;
    }

    final List<String> alive = [];
    for (int i = 0; i < pool.length; i += 60) {
      final end = (i + 60 > pool.length) ? pool.length : i + 60;
      await Future.wait(pool.sublist(i, end).map((link) async {
        if (await _tcpOk(_hostPort(link))) alive.add(link);
      }));
      onProgress(end, pool.length, verified.length);
      if (alive.length >= 60) break;
    }

    for (int i = 0; i < alive.length; i++) {
      final link = alive[i];
      try {
        final cfg = FlutterV2ray.parseFromURL(link).getFullConfiguration();
        final ms1 = await v2rayEngine
            .getServerDelay(config: cfg, url: 'http://cp.cloudflare.com/generate_204')
            .timeout(const Duration(milliseconds: 3500), onTimeout: () => -1);
        if (ms1 > 0 && ms1 < 3500) {
          final ms2 = await v2rayEngine
              .getServerDelay(config: cfg, url: 'http://cp.cloudflare.com/generate_204')
              .timeout(const Duration(milliseconds: 3000), onTimeout: () => -1);
          if (ms2 > 0 && ms2 < 3500) {
            final proto = link.split('://').first.toUpperCase();
            final item = TestedConfig(
              rawConfig: link,
              protocol: proto,
              remark: _extractRemark(link, proto),
              avgPingMs: (ms1 + ms2) ~/ 2,
              jitterMs: (ms1 - ms2).abs(),
              tlsVerified: true,
            );
            verified.add(item);
            onServerFound(item);
          }
        }
      } catch (_) {}
      onProgress(i + 1, alive.length, verified.length);
      if (verified.length >= 6) break;
    }

    verified.sort((a, b) => a.avgPingMs.compareTo(b.avgPingMs));
    return verified;
  }
}
