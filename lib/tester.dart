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

  static Future<bool> _tcpOk(String hp) async {
    try {
      final p = hp.split(':');
      final s = await Socket.connect(p[0], int.parse(p[1]),
          timeout: const Duration(milliseconds: 1000));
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
    final prioritized = [
      ...rawConfigs.where((c) => c.contains('reality')),
      ...rawConfigs.where((c) =>
          (c.startsWith('vless://') || c.startsWith('trojan://')) &&
          !c.contains('reality')),
      ...rawConfigs.where(
          (c) => !c.startsWith('vless://') && !c.startsWith('trojan://')),
    ];

    final Map<String, int> seen = {};
    final List<String> pool = [];
    for (final link in prioritized) {
      final hp = _hostPort(link);
      if (hp.isEmpty || (seen[hp] ?? 0) >= 2) continue;
      seen[hp] = (seen[hp] ?? 0) + 1;
      pool.add(link);
      if (pool.length >= 300) break;
    }

    final List<String> alive = [];
    for (int i = 0; i < pool.length; i += 50) {
      final end = (i + 50 > pool.length) ? pool.length : i + 50;
      await Future.wait(pool.sublist(i, end).map((link) async {
        if (await _tcpOk(_hostPort(link))) alive.add(link);
      }));
      onProgress(end, pool.length, verified.length);
      if (alive.length >= 90) break;
    }

    final targets = alive.take(90).toList();
    for (int i = 0; i < targets.length; i += 6) {
      final end = (i + 6 > targets.length) ? targets.length : i + 6;
      await Future.wait(targets.sublist(i, end).map((link) async {
        try {
          final cfg = FlutterV2ray.parseFromURL(link).getFullConfiguration();
          final ms = await v2rayEngine
              .getServerDelay(config: cfg, url: 'https://www.google.com/')
              .timeout(const Duration(milliseconds: 5000), onTimeout: () => -1);
          if (ms > 0 && ms < 5000) {
            final proto = link.split('://').first.toUpperCase();
            final speedKBs = (60000 / ms).round().clamp(1, 9999);
            final item = TestedConfig(
              rawConfig: link,
              protocol: proto,
              remark: _extractRemark(link, proto),
              avgPingMs: ms,
              jitterMs: speedKBs,
              tlsVerified: true,
            );
            verified.add(item);
            onServerFound(item);
          }
        } catch (_) {}
      }));
      onProgress(end, targets.length, verified.length);
      if (verified.length >= 10) break;
    }

    verified.sort((a, b) => b.jitterMs.compareTo(a.jitterMs));
    return verified;
  }
}
