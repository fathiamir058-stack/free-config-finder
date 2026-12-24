import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'warp_generator.dart';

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
  final bool isCloudflarePort;

  _ParsedServer({
    required this.host,
    required this.port,
    required this.protocol,
    required this.remark,
    required this.sni,
    required this.hasTls,
    required this.isCloudflarePort,
  });
}

class _StabilityResult {
  final int avg;
  final int jitter;
  final bool tlsOk;

  _StabilityResult(this.avg, this.jitter, this.tlsOk);
}

class ConfigTester {
  static final Set<int> _cfPorts = {443, 2053, 2083, 2087, 2096, 8443};

  static bool _isIpAddress(String host) {
    return RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);
  }

  // جایگزینی آی‌پی سوخته با آی‌پی تمیز واقعی روی کانفیگ‌های مبتنی بر CDN
  static String _injectCleanIpIfApplicable(
      String link, _ParsedServer server, String? cleanIp) {
    if (cleanIp == null || cleanIp.isEmpty) return link;
    // فقط زمانی آی‌پی را جایگزین کن که کانفیگ دارای SNI دامنه معتبر و پورت CDN باشد
    if (!server.hasTls ||
        !server.isCloudflarePort ||
        _isIpAddress(server.sni) ||
        server.sni == server.host) {
      return link;
    }

    try {
      if (link.startsWith('vmess://')) {
        final b64 = link.substring(8).trim();
        final decoded = utf8.decode(base64.decode(base64.normalize(b64)));
        final jsonMap = json.decode(decoded);
        if (jsonMap is Map) {
          jsonMap['add'] = cleanIp;
          final oldPs = jsonMap['ps']?.toString() ?? 'VMess';
          jsonMap['ps'] = '$oldPs [CleanIP]';
          return 'vmess://${base64Encode(utf8.encode(json.encode(jsonMap)))}';
        }
      } else if (link.startsWith('vless://') || link.startsWith('trojan://')) {
        final uri = Uri.parse(link);
        final newFragment = uri.fragment.isNotEmpty
            ? '${Uri.decodeComponent(uri.fragment)} [CleanIP]'
            : '${server.protocol} [CleanIP]';
        final updatedUri = uri.replace(
          host: cleanIp,
          fragment: Uri.encodeComponent(newFragment),
        );
        return updatedUri.toString();
      }
    } catch (_) {}
    return link;
  }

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
        final sni = jsonMap['sni']?.toString() ??
            (jsonMap['host']?.toString() ?? host);
        if (host.isNotEmpty && port > 0) {
          return _ParsedServer(
            host: host,
            port: port,
            protocol: protocol,
            remark: remark,
            sni: sni.isNotEmpty ? sni : host,
            hasTls: tls,
            isCloudflarePort: _cfPorts.contains(port),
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
        final sni = uri.queryParameters['sni'] ??
            (uri.queryParameters['host'] ?? host);
        final hasTls = security == 'tls' ||
            security == 'reality' ||
            protocol == 'TROJAN';
        if (host.isNotEmpty && port > 0) {
          return _ParsedServer(
            host: host,
            port: port,
            protocol: protocol,
            remark: remark,
            sni: sni.isNotEmpty ? sni : host,
            hasTls: hasTls,
            isCloudflarePort: _cfPorts.contains(port),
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
        timeout: const Duration(milliseconds: 1800),
      );
      stopwatch.stop();
      socket.destroy();
      return stopwatch.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }

  // تست واقعی تبادل HTTP از داخل سوکت رمزنگاری‌شده TLS (حذف سرورهای مرده)
  static Future<int> _verifyRealHttpOverTls(
      String host, int port, String sni) async {
    Socket? rawSocket;
    SecureSocket? secureSocket;
    final stopwatch = Stopwatch()..start();
    try {
      rawSocket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 1800),
      );
      secureSocket = await SecureSocket.secure(
        rawSocket,
        host: sni,
        onBadCertificate: (_) => true,
      ).timeout(const Duration(milliseconds: 2200));

      // ارسال درخواست واقعی HTTP HEAD برای تایید عبور داده
      secureSocket.write('HEAD / HTTP/1.1\r\nHost: $sni\r\nConnection: close\r\n\r\n');
      await secureSocket.flush();

      final firstChunk = await secureSocket.first.timeout(
        const Duration(milliseconds: 2200),
      );
      stopwatch.stop();
      secureSocket.destroy();

      if (firstChunk.isNotEmpty) {
        return stopwatch.elapsedMilliseconds;
      }
    } catch (_) {
      try {
        secureSocket?.destroy();
        rawSocket?.destroy();
      } catch (_) {}
    }
    return -1;
  }

  static Future<_StabilityResult?> _measureRealStability(
      _ParsedServer server) async {
    if (server.hasTls) {
      // برای سرورهای TLS: تست واقعی HTTP Over TLS انجام می‌دهیم
      final r1 = await _verifyRealHttpOverTls(server.host, server.port, server.sni);
      if (r1 <= 0) return null;

      await Future.delayed(const Duration(milliseconds: 150));
      final r2 = await _verifyRealHttpOverTls(server.host, server.port, server.sni);
      if (r2 <= 0) return null;

      final avg = ((r1 + r2) / 2).round();
      final jitter = (r1 - r2).abs();
      if (jitter > 450) return null;

      return _StabilityResult(avg, jitter, true);
    } else {
      // برای سرورهای غیر TLS: تست ۳ مرحله‌ای TCP
      final p1 = await _singleTcpPing(server.host, server.port);
      if (p1 <= 0) return null;

      await Future.delayed(const Duration(milliseconds: 150));
      final p2 = await _singleTcpPing(server.host, server.port);
      if (p2 <= 0) return null;

      await Future.delayed(const Duration(milliseconds: 150));
      final p3 = await _singleTcpPing(server.host, server.port);
      if (p3 <= 0) return null;

      final pings = [p1, p2, p3]..sort();
      final avg = ((p1 + p2 + p3) / 3).round();
      final jitter = pings.last - pings.first;
      if (jitter > 400) return null;

      return _StabilityResult(avg, jitter, false);
    }
  }

  static Future<List<TestedConfig>> testConfigs(
    List<String> rawConfigs, {
    required Function(int checked, int total, int stable) onProgress,
    int maxToTest = 140,
  }) async {
    final List<TestedConfig> stableList = [];

    // ابتدا یک آی‌پی تمیز واقعی روی اینترنت کاربر پیدا می‌کنیم تا کانفیگ‌های CDN زنده شوند
    final cleanIps = await WarpGenerator.findCleanTcpIps(30);
    final String? bestCleanIp = cleanIps.isNotEmpty ? cleanIps.first.ip : null;

    final prioritized = [
      ...rawConfigs.where((c) => c.startsWith('vless://') || c.startsWith('trojan://')),
      ...rawConfigs.where((c) => !c.startsWith('vless://') && !c.startsWith('trojan://')),
    ];

    final targets = prioritized.take(maxToTest).toList();
    int checkedCount = 0;

    const int batchSize = 20;
    for (int i = 0; i < targets.length; i += batchSize) {
      final end = (i + batchSize > targets.length) ? targets.length : i + batchSize;
      final batch = targets.sublist(i, end);

      await Future.wait(batch.map((config) async {
        final initialServer = _parseConfig(config);
        if (initialServer != null) {
          // تزریق آی‌پی تمیز در صورت امکان
          final upgradedConfig =
              _injectCleanIpIfApplicable(config, initialServer, bestCleanIp);
          final finalServer = _parseConfig(upgradedConfig) ?? initialServer;

          final stability = await _measureRealStability(finalServer);
          if (stability != null) {
            stableList.add(TestedConfig(
              rawConfig: upgradedConfig,
              protocol: finalServer.protocol,
              remark: finalServer.remark,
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
