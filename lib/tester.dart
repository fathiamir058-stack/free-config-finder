import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

class _ParsedServer {
  final String host;
  final int port;
  final String protocol;
  final String remark;
  final String sni;
  final bool hasTls;

  _ParsedServer({
    required this.host,
    required this.port,
    required this.protocol,
    required this.remark,
    required this.sni,
    required this.hasTls,
  });
}

class _StabilityResult {
  final int avg;
  final int jitter;
  final bool tlsOk;

  _StabilityResult(this.avg, this.jitter, this.tlsOk);
}

class ConfigTester {
  static _ParsedServer? _parseConfig(String link) {
    try {
      final protocol = link.split('://').first.toUpperCase();

      if (link.startsWith('vmess://')) {
        final b64 = link.substring(8).trim();
        final decoded = utf8.decode(base64.decode(base64.normalize(b64)));
        final jsonMap = json.decode(decoded);
        final host = jsonMap['add']?.toString() ?? '';
        final port = int.tryParse(jsonMap['port']?.toString() ?? '') ?? 0;
        final remark = jsonMap['ps']?.toString() ?? 'VMess Server';
        final tls = jsonMap['tls']?.toString() == 'tls';
        final sni = jsonMap['sni']?.toString() ?? host;
        if (host.isNotEmpty && port > 0) {
          return _ParsedServer(
            host: host,
            port: port,
            protocol: protocol,
            remark: remark,
            sni: sni.isNotEmpty ? sni : host,
            hasTls: tls,
          );
        }
      } else {
        final uri = Uri.parse(link);
        final host = uri.host;
        final port = uri.port;
        final remark = uri.fragment.isNotEmpty
            ? Uri.decodeComponent(uri.fragment)
            : '$protocol Server';
        final security = uri.queryParameters['security'] ?? '';
        final sni = uri.queryParameters['sni'] ?? host;
        final hasTls = security == 'tls' || security == 'reality' || protocol == 'TROJAN';
        if (host.isNotEmpty && port > 0) {
          return _ParsedServer(
            host: host,
            port: port,
            protocol: protocol,
            remark: remark,
            sni: sni.isNotEmpty ? sni : host,
            hasTls: hasTls,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<int> _singleTcpPing(String host, int port) async {
    final stopwatch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 2000),
      );
      stopwatch.stop();
      socket.destroy();
      return stopwatch.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }

  // تست واقعی دست‌دهی رمزنگاری TLS همراه با ارسال SNI استاندارد
  static Future<bool> _verifyTlsHandshake(String host, int port, String sni) async {
    Socket? rawSocket;
    SecureSocket? secureSocket;
    try {
      rawSocket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 2000),
      );
      secureSocket = await SecureSocket.secure(
        rawSocket,
        host: sni,
        onBadCertificate: (_) => true,
      ).timeout(const Duration(milliseconds: 2500));
      secureSocket.destroy();
      return true;
    } catch (_) {
      try {
        secureSocket?.destroy();
        rawSocket?.destroy();
      } catch (_) {}
      return false;
    }
  }

  static Future<_StabilityResult?> _measureStability(_ParsedServer server) async {
    final p1 = await _singleTcpPing(server.host, server.port);
    if (p1 <= 0) return null;

    await Future.delayed(const Duration(milliseconds: 200));
    final p2 = await _singleTcpPing(server.host, server.port);
    if (p2 <= 0) return null;

    await Future.delayed(const Duration(milliseconds: 200));
    final p3 = await _singleTcpPing(server.host, server.port);
    if (p3 <= 0) return null;

    final pings = [p1, p2, p3]..sort();
    final avg = ((p1 + p2 + p3) / 3).round();
    final jitter = pings.last - pings.first;

    if (jitter > 400) return null;

    bool tlsOk = false;
    if (server.hasTls) {
      tlsOk = await _verifyTlsHandshake(server.host, server.port, server.sni);
    }

    return _StabilityResult(avg, jitter, tlsOk);
  }

  static Future<List<TestedConfig>> testConfigs(
    List<String> rawConfigs, {
    required Function(int checked, int total, int stable) onProgress,
    int maxToTest = 160,
  }) async {
    final List<TestedConfig> stableList = [];

    final prioritized = [
      ...rawConfigs.where((c) => c.startsWith('vless://') || c.startsWith('trojan://')),
      ...rawConfigs.where((c) => !c.startsWith('vless://') && !c.startsWith('trojan://')),
    ];

    final targets = prioritized.take(maxToTest).toList();
    int checkedCount = 0;

    const int batchSize = 20;
    for (int i = 0; i < targets.length; i += batchSize) {
      final batch = targets.sublist(
        i,
        (i + batchSize > targets.length) ? targets.length : i + batchSize,
      );

      await Future.wait(batch.map((config) async {
        final server = _parseConfig(config);
        if (server != null) {
          final stability = await _measureStability(server);
          if (stability != null) {
            stableList.add(TestedConfig(
              rawConfig: config,
              protocol: server.protocol,
              remark: server.remark,
              avgPingMs: stability.avg,
              jitterMs: stability.jitter,
              tlsVerified: stability.tlsOk,
            ));
          }
        }
        checkedCount++;
        onProgress(checkedCount, targets.length, stableList.length);
      }));
    }

    stableList.sort((a, b) {
      if (a.tlsVerified != b.tlsVerified) {
        return a.tlsVerified ? -1 : 1;
      }
      return (a.avgPingMs + a.jitterMs).compareTo(b.avgPingMs + b.jitterMs);
    });

    return stableList;
  }
}
