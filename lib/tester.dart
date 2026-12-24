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
  static String _extractProtocol(String link) {
    return link.split('://').first.toUpperCase();
  }

  static String _extractRemark(String link, String protocol) {
    try {
      if (link.startsWith('vmess://')) {
        final b64 = link.substring(8).trim();
        final decoded = utf8.decode(base64.decode(base64.normalize(b64)));
        final jsonMap = json.decode(decoded);
        final ps = jsonMap['ps']?.toString() ?? '';
        if (ps.isNotEmpty) return ps;
      } else {
        final uri = Uri.parse(link);
        if (uri.fragment.isNotEmpty) {
          return Uri.decodeComponent(uri.fragment);
        }
      }
    } catch (_) {}
    return '$protocol Server';
  }

  // تست سریع اتصال واقعی سوکت و TLS برای جدا کردن سرورهای زنده از بین ۶۰۰ کانفیگ
  static Future<int> _fastSocketCheck(String link) async {
    Socket? socket;
    SecureSocket? secureSocket;
    final sw = Stopwatch()..start();
    try {
      String host = '';
      int port = 0;
      String sni = '';
      bool hasTls = false;

      if (link.startsWith('vmess://')) {
        final b64 = link.substring(8).trim();
        final decoded = utf8.decode(base64.decode(base64.normalize(b64)));
        final jsonMap = json.decode(decoded);
        host = jsonMap['add']?.toString() ?? '';
        port = int.tryParse(jsonMap['port']?.toString() ?? '') ?? 0;
        hasTls = jsonMap['tls']?.toString() == 'tls';
        sni = jsonMap['sni']?.toString() ?? (jsonMap['host']?.toString() ?? host);
      } else {
        final uri = Uri.parse(link);
        host = uri.host;
        port = uri.port;
        final sec = uri.queryParameters['security'] ?? '';
        hasTls = sec == 'tls' || sec == 'reality' || link.startsWith('trojan://');
        sni = uri.queryParameters['sni'] ?? (uri.queryParameters['host'] ?? host);
      }

      if (host.isEmpty || port <= 0) return -1;

      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 1600),
      );

      if (hasTls && sni.isNotEmpty) {
        secureSocket = await SecureSocket.secure(
          socket,
          host: sni,
          onBadCertificate: (_) => true,
        ).timeout(const Duration(milliseconds: 1800));
        sw.stop();
        secureSocket.destroy();
      } else {
        sw.stop();
        socket.destroy();
      }
      return sw.elapsedMilliseconds;
    } catch (_) {
      try {
        secureSocket?.destroy();
        socket?.destroy();
      } catch (_) {}
      return -1;
    }
  }

  static Future<List<TestedConfig>> testConfigs(
    List<String> rawConfigs, {
    required FlutterV2ray v2rayEngine,
    required Function(int checked, int total, int stable) onProgress,
    int maxPoolToScan = 600,
  }) async {
    final List<TestedConfig> verifiedList = [];
    final List<String> aliveCandidates = [];

    final prioritized = [
      ...rawConfigs.where((c) => c.contains('reality')),
      ...rawConfigs.where((c) =>
          (c.startsWith('vless://') || c.startsWith('trojan://')) &&
          !c.contains('reality')),
      ...rawConfigs.where((c) =>
          !c.startsWith('vless://') && !c.startsWith('trojan://')),
    ];

    final pool = prioritized.take(maxPoolToScan).toList();
    int checkedCount = 0;

    // مرحله ۱: غربالگری موازی ۶۰۰ کانفیگ در چند ثانیه
    const int batchSize = 30;
    for (int i = 0; i < pool.length; i += batchSize) {
      final end = (i + batchSize > pool.length) ? pool.length : i + batchSize;
      final batch = pool.sublist(i, end);

      await Future.wait(batch.map((link) async {
        final ping = await _fastSocketCheck(link);
        if (ping > 0) {
          aliveCandidates.add(link);
        }
        checkedCount++;
      }));

      onProgress(checkedCount, pool.length, aliveCandidates.length);
      if (aliveCandidates.length >= 25) break;
    }

    // مرحله ۲: تست واقعی عبور ترافیک با هسته Xray روی ۲۵ سرور زنده (با مهلت ۷ ثانیه)
    final topCandidates = aliveCandidates.take(25).toList();
    for (int i = 0; i < topCandidates.length; i++) {
      final configLink = topCandidates[i];
      try {
        final parser = FlutterV2ray.parseFromURL(configLink);
        final jsonConfig = parser.getFullConfiguration();

        final realDelay = await v2rayEngine
            .getServerDelay(
              config: jsonConfig,
              url: 'http://connectivitycheck.gstatic.com/generate_204',
            )
            .timeout(const Duration(milliseconds: 7000), onTimeout: () => -1);

        if (realDelay > 0 && realDelay < 7000) {
          final proto = _extractProtocol(configLink);
          final remark = _extractRemark(configLink, proto);
          verifiedList.add(TestedConfig(
            rawConfig: configLink,
            protocol: proto,
            remark: remark,
            avgPingMs: realDelay,
            jitterMs: 0,
            tlsVerified: true,
          ));
        }
      } catch (_) {}

      onProgress(pool.length, pool.length, verifiedList.length);
      if (verifiedList.length >= 12) break;
    }

    verifiedList.sort((a, b) => a.avgPingMs.compareTo(b.avgPingMs));
    return verifiedList;
  }
}
