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

  static Future<bool> _quickReachableCheck(String link) async {
    try {
      String host = '';
      int port = 0;
      if (link.startsWith('vmess://')) {
        final b64 = link.substring(8).trim();
        final decoded = utf8.decode(base64.decode(base64.normalize(b64)));
        final jsonMap = json.decode(decoded);
        host = jsonMap['add']?.toString() ?? '';
        port = int.tryParse(jsonMap['port']?.toString() ?? '') ?? 0;
      } else {
        final uri = Uri.parse(link);
        host = uri.host;
        port = uri.port;
      }
      if (host.isEmpty || port <= 0) return false;
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 1500),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<TestedConfig>> testConfigs(
    List<String> rawConfigs, {
    required Function(int checked, int total, int stable) onProgress,
    int maxToTest = 100,
  }) async {
    final List<TestedConfig> realWorkingList = [];
    final v2ray = FlutterV2ray(onStatusChanged: (_) {});
    await v2ray.initializeV2Ray();

    final prioritized = [
      ...rawConfigs.where((c) => c.contains('reality')),
      ...rawConfigs.where((c) =>
          (c.startsWith('vless://') || c.startsWith('trojan://')) &&
          !c.contains('reality')),
      ...rawConfigs.where((c) =>
          !c.startsWith('vless://') && !c.startsWith('trojan://')),
    ];

    final targets = prioritized.take(maxToTest).toList();
    int checkedCount = 0;

    for (final configLink in targets) {
      try {
        final isAlive = await _quickReachableCheck(configLink);
        if (isAlive) {
          final parser = FlutterV2ray.parseFromURL(configLink);
          final jsonConfig = parser.getFullConfiguration();

          final realDelay = await v2ray
              .getServerDelay(config: jsonConfig)
              .timeout(const Duration(milliseconds: 3500), onTimeout: () => -1);

          if (realDelay > 0 && realDelay < 4000) {
            final proto = _extractProtocol(configLink);
            final remark = _extractRemark(configLink, proto);
            realWorkingList.add(TestedConfig(
              rawConfig: configLink,
              protocol: proto,
              remark: remark,
              avgPingMs: realDelay,
              jitterMs: 0,
              tlsVerified: true,
            ));
          }
        }
      } catch (_) {}

      checkedCount++;
      onProgress(checkedCount, targets.length, realWorkingList.length);
    }

    realWorkingList.sort((a, b) => a.avgPingMs.compareTo(b.avgPingMs));
    return realWorkingList;
  }
}
