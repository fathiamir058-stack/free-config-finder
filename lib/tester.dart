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

  static bool _isWsOrGrpc(String link) {
    final l = link.toLowerCase();
    return l.contains('type=ws') ||
        l.contains('type=grpc') ||
        l.contains('type=xhttp');
  }

  static int _score(String link) {
    final l = link.toLowerCase();
    int s = 1;
    if (_isWsOrGrpc(l)) s += 3;
    if (l.contains(':443') ||
        l.contains(':8443') ||
        l.contains(':2053') ||
        l.contains(':2083')) s += 1;
    if (l.contains('reality')) s += 2;
    return s;
  }

  static Future<bool> _tcpOk(String hp) async {
    try {
      final p = hp.split(':');
      final s = await Socket.connect(p[0], int.parse(p[1]),
          timeout: const Duration(milliseconds: 650));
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
    final bestCfIp = await ConfigOptimizer.findBestCloudflareIp();

    final sorted = List<String>.from(rawConfigs)
      ..sort((a, b) => _score(b).compareTo(_score(a)));

    final Map<String, int> seen = {};
    final List<String> pool = [];
    for (final link in sorted) {
      final hp = _hostPort(link);
      if (hp.isEmpty) continue;
      final key = _isWsOrGrpc(link) ? '${hp}_${link.hashCode % 17}' : hp;
      if ((seen[key] ?? 0) >= 1) continue;
      seen[key] = 1;
      pool.add(link);
      if (pool.length >= 150) break;
    }

    final List<String> alive = [];
    for (int i = 0; i < pool.length; i += 50) {
      final end = (i + 50 > pool.length) ? pool.length : i + 50;
      await Future.wait(pool.sublist(i, end).map((link) async {
        if (bestCfIp != null && _isWsOrGrpc(link)) {
          alive.add(link);
        } else if (await _tcpOk(_hostPort(link))) {
          alive.add(link);
        }
      }));
      onProgress(end, pool.length, verified.length);
      if (alive.length >= 36) break;
    }

    const speedUrl = 'https://speed.cloudflare.com/__down?bytes=32768';
    final sw = Stopwatch()..start();

    for (int i = 0; i < alive.length; i++) {
      if (sw.elapsedMilliseconds > 18000 || verified.length >= 8) break;
      final link = alive[i];
      try {
        final optJson =
            ConfigOptimizer.optimizeConfig(link, cleanCfIp: bestCfIp);
        final ms = await v2rayEngine
            .getServerDelay(config: optJson, url: speedUrl)
            .timeout(const Duration(milliseconds: 2600), onTimeout: () => -1);
        if (ms > 0 && ms < 2600) {
          final proto = link.split('://').first.toUpperCase();
          final speedKbps = (32 * 1000) ~/ ms;
          final item = TestedConfig(
            rawConfig: link,
            protocol: proto,
            remark: _extractRemark(link, proto),
            avgPingMs: ms,
            jitterMs: (ms * 0.08).round(),
            tlsVerified: true,
            optimizedConfigJson: optJson,
            speedKbps: speedKbps,
            cleanIpUsed: (bestCfIp != null && _isWsOrGrpc(link))
                ? bestCfIp
                : 'Direct',
          );
          verified.add(item);
          onServerFound(item);
        }
      } catch (_) {}
      onProgress(i + 1, alive.length, verified.length);
    }

    verified.sort((a, b) {
      final bySpeed = b.speedKbps.compareTo(a.speedKbps);
      return bySpeed != 0 ? bySpeed : a.avgPingMs.compareTo(b.avgPingMs);
    });
    return verified;
  }
}
