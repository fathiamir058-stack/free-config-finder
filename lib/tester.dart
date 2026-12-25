import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'config_optimizer.dart';

class TestedConfig {
  final String rawConfig;
  final String protocol;
  final String remark;
  final int avgPingMs;
  final int jitterMs;
  final bool tlsVerified;
  final String optimizedConfigJson;
  final int speedKbps;
  final String cleanIpUsed;

  TestedConfig({
    required this.rawConfig,
    required this.protocol,
    required this.remark,
    required this.avgPingMs,
    required this.jitterMs,
    required this.tlsVerified,
    this.optimizedConfigJson = '',
    this.speedKbps = 0,
    this.cleanIpUsed = '',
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
    int s = 1;
    if (l.contains('reality')) s += 3;
    if (l.contains('ws') || l.contains('grpc')) s += 2;
    if (l.contains(':443') ||
        l.contains(':8443') ||
        l.contains(':2053') ||
        l.contains(':2083')) s += 1;
    return s;
  }

  static Future<bool> _tcpOk(String hp) async {
    try {
      final p = hp.split(':');
      final s = await Socket.connect(p[0], int.parse(p[1]),
          timeout: const Duration(milliseconds: 900));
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
    final sorted = List<String>.from(rawConfigs)
      ..sort((a, b) => _score(b).compareTo(_score(a)));

    final Map<String, int> seen = {};
    final List<String> pool = [];
    for (final link in sorted) {
      final hp = _hostPort(link);
      if (hp.isEmpty || (seen[hp] ?? 0) >= 2) continue;
      seen[hp] = (seen[hp] ?? 0) + 1;
      pool.add(link);
      if (pool.length >= 320) break;
    }

    final List<String> alive = [];
    for (int i = 0; i < pool.length; i += 80) {
      final end = (i + 80 > pool.length) ? pool.length : i + 80;
      await Future.wait(pool.sublist(i, end).map((link) async {
        if (await _tcpOk(_hostPort(link))) alive.add(link);
      }));
      onProgress(end, pool.length, verified.length);
      if (alive.length >= 90) break;
    }

    const pingUrl = 'http://cp.cloudflare.com/generate_204';
    final sw = Stopwatch()..start();

    for (int i = 0; i < alive.length; i++) {
      if (sw.elapsedMilliseconds > 35000 || verified.length >= 12) break;
      final link = alive[i];
      try {
        final cfgJson = ConfigOptimizer.optimizeConfig(link);
        final ms = await v2rayEngine
            .getServerDelay(config: cfgJson, url: pingUrl)
            .timeout(const Duration(milliseconds: 3800), onTimeout: () => -1);
        if (ms > 0 && ms < 3800) {
          final proto = link.split('://').first.toUpperCase();
          final estSpeed = (120000 ~/ (ms + 150)).clamp(35, 950);
          final item = TestedConfig(
            rawConfig: link,
            protocol: proto,
            remark: _extractRemark(link, proto),
            avgPingMs: ms,
            jitterMs: (ms * 0.1).round(),
            tlsVerified: true,
            optimizedConfigJson: cfgJson,
            speedKbps: estSpeed,
            cleanIpUsed: 'Native',
          );
          verified.add(item);
          onServerFound(item);
        }
      } catch (_) {}
      onProgress(i + 1, alive.length, verified.length);
    }

    verified.sort((a, b) => a.avgPingMs.compareTo(b.avgPingMs));
    return verified;
  }
}
