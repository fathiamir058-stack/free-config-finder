import 'dart:convert';
import 'package:http/http.dart' as http;

class ConfigCollector {
  // لیست منابع عمومی و معتبر در گیت‌هاب که روزانه آپدیت می‌شوند
  static final List<String> _sources = [
    'https://raw.githubusercontent.com/barry-far/V2ray-Config/main/All_Configs_Sub.txt',
    'https://raw.githubusercontent.com/yebekhe/TVC/main/subscriptions/xray/normal/mix',
    'https://raw.githubusercontent.com/mahdibland/V2RayAggregator/master/sub/sub_merge.txt',
    'https://raw.githubusercontent.com/Epodonios/v2ray-configs/main/All_Configs_Sub.txt',
  ];

  // متد اصلی برای جمع‌آوری، رمزگشایی و حذف موارد تکراری
  static Future<List<String>> fetchAllConfigs() async {
    final Set<String> uniqueConfigs = {};

    for (String url in _sources) {
      try {
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          String rawData = response.body.trim();

          // اگر محتوا به صورت Base64 کدگذاری شده باشد، آن را باز می‌کنیم
          if (!rawData.contains('://')) {
            try {
              rawData = utf8.decode(base64.decode(rawData));
            } catch (_) {}
          }

          // جدا کردن خط به خط و استخراج لینک‌های معتبر
          final lines = rawData.split(RegExp(r'\r?\n'));
          for (var line in lines) {
            final cleanLine = line.trim();
            if (cleanLine.startsWith('vless://') ||
                cleanLine.startsWith('vmess://') ||
                cleanLine.startsWith('trojan://') ||
                cleanLine.startsWith('ss://')) {
              uniqueConfigs.add(cleanLine);
            }
          }
        }
      } catch (e) {
        // اگر یکی از منابع موقتاً در دسترس نبود، برنامه متوقف نمی‌شود و سراغ بعدی می‌رود
        continue;
      }
    }

    return uniqueConfigs.toList();
  }
}
