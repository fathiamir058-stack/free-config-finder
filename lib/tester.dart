import 'dart:async';
import 'dart:convert';
import 'dart:io';

// مدل داده برای نگهداری هر کانفیگ همراه با پینگ و نام نمایشی آن
class TestedConfig {
  final String rawConfig;
  final String protocol;
  final String remark;
  final int pingMs;

  TestedConfig({
    required this.rawConfig,
    required this.protocol,
    required this.remark,
    required this.pingMs,
  });
}

class ConfigTester {
  // استخراج آدرس سرور (Host)، پورت (Port) و نام کانفیگ (Remark) از لینک‌ها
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
        // پشتیبانی از vless، trojan و ss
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

  // تست پینگ واقعی TCP روی اینترنت گوشی کاربر
  static Future<int> _measurePing(String host, int port) async {
    final stopwatch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 2500), // حداکثر ۲.۵ ثانیه صبر برای پاسخ
      );
      stopwatch.stop();
      socket.destroy();
      return stopwatch.elapsedMilliseconds;
    } catch (_) {
      return -1; // یعنی سرور قطع یا مسدود است
    }
  }

  // تست همزمان کانفیگ‌ها به صورت دسته‌ای (Batch) برای سرعت بالا و جلوگیری از هنگ گوشی
  static Future<List<TestedConfig>> testConfigs(
    List<String> rawConfigs, {
    required Function(int checked, int total, int working) onProgress,
    int maxToTest = 120, // تست تا ۱۲۰ کانفیگ برای سرعت و دقت بهینه
  }) async {
    final List<TestedConfig> workingList = [];
    final targets = rawConfigs.take(maxToTest).toList();
    int checkedCount = 0;

    // تست ۲۰ سرور به صورت همزمان در هر موج
    const int batchSize = 20;
    for (int i = 0; i < targets.length; i += batchSize) {
      final batch = targets.sublist(
        i,
        (i + batchSize > targets.length) ? targets.length : i + batchSize,
      );

      await Future.wait(batch.map((config) async {
        final info = _parseConfig(config);
        if (info != null) {
          final ping = await _measurePing(info['host'], info['port']);
          if (ping > 0) {
            workingList.add(TestedConfig(
              rawConfig: config,
              protocol: info['protocol'],
              remark: info['remark'],
              pingMs: ping,
            ));
          }
        }
        checkedCount++;
        onProgress(checkedCount, targets.length, workingList.length);
      }));
    }

    // مرتب‌سازی از کمترین پینگ (سریع‌ترین) به بیشترین پینگ
    workingList.sort((a, b) => a.pingMs.compareTo(b.pingMs));
    return workingList;
  }
}
