import 'dart:async';
import 'dart:convert';
import 'dart:io';

class TestedConfig {
  final String rawConfig;
  final String protocol;
  final String remark;
  final int avgPingMs;
  final int jitterMs; // میزان نوسان پینگ (هرچه کمتر، پایدارتر)

  TestedConfig({
    required this.rawConfig,
    required this.protocol,
    required this.remark,
    required this.avgPingMs,
    required this.jitterMs,
  });
}

class ConfigTester {
  static Map<String, dynamic>? _parseConfig(String link) {
    try {
      final protocol = link.split('://').first.toUpperCase();

      if (link.startsWith('vmess://')) {
        final b64 = link.substring(8).trim();
        final decoded = utf8.decode(base64.decode(base64.normalize(b64)));
        final jsonMap = json.decode(decoded);
        final host = jsonMap['add']?.toString() ?? '';
        final port = int.tryParse(jsonMap['port']?.toString() ?? '') ?? 0;
        final remark = jsonMap['ps']?.toString() ?? 'VMess Server';
        if (host.isNotEmpty && port > 0) {
          return {'host': host, 'port': port, 'protocol': protocol, 'remark': remark};
        }
      } else {
        final uri = Uri.parse(link);
        final host = uri.host;
        final port = uri.port;
        final remark = uri.fragment.isNotEmpty
            ? Uri.decodeComponent(uri.fragment)
            : '$protocol Server';
        if (host.isNotEmpty && port > 0) {
          return {'host': host, 'port': port, 'protocol': protocol, 'remark': remark};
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

  // تست پایداری ۳ مرحله‌ای: اگر حتی یکی از ۳ تست خطا بدهد یا نوسان شدید باشد، سرور رد می‌شود
  static Future?> _measureStability(String host, int port) async {
    // تست اول (اگر همین اول قطع بود، سریع رد شود)
    final p1 = await _singleTcpPing(host, port);
    if (p1 <= 0) return null;

    await Future.delayed(const Duration(milliseconds: 200));
    final p2 = await _singleTcpPing(host, port);
    if (p2 <= 0) return null;

    await Future.delayed(const Duration(milliseconds: 200));
    final p3 = await _singleTcpPing(host, port);
    if (p3 <= 0) return null;

    final pings = [p1, p2, p3]..sort();
    final avg = ((p1 + p2 + p3) / 3).round();
    final jitter = pings.last - pings.first; // اختلاف بیشترین و کمترین پینگ

    // اگر نوسان بیشتر از ۴۰۰ میلی‌ثانیه باشد، سرور ناپایدار است و حذف می‌شود
    if (jitter > 400) return null;

    return {'avg': avg, 'jitter': jitter};
  }

  static Future<List<TestedConfig>> testConfigs(
    List<String> rawConfigs, {
    required Function(int checked, int total, int stable) onProgress,
    int maxToTest = 160,
  }) async {
    final List<TestedConfig> stableList = [];

    // اولویت دادن به VLESS و Trojan در لیست تست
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
        final info = _parseConfig(config);
        if (info != null) {
          final stability = await _measureStability(info['host'], info['port']);
          if (stability != null) {
            stableList.add(TestedConfig(
              rawConfig: config,
              protocol: info['protocol'],
              remark: info['remark'],
              avgPingMs: stability['avg']!,
              jitterMs: stability['jitter']!,
            ));
          }
        }
        checkedCount++;
        onProgress(checkedCount, targets.length, stableList.length);
      }));
    }

    // مرتب‌سازی هوشمند بر اساس ترکیب میانگین پینگ + نوسان (پایدارترین و سریع‌ترین‌ها در صدر)
    stableList.sort((a, b) => (a.avgPingMs + a.jitterMs).compareTo(b.avgPingMs + b.jitterMs));
    return stableList;
  }
}
