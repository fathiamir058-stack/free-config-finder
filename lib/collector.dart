import 'dart:convert';
import 'package:http/http.dart' as http;

class ConfigCollector {
  // استفاده از CDNهای جهانی (jsDelivr / Fastly) و آینه‌های باز که بدون فیلترشکن در ایران در دسترس هستند
  static final List<String> _sources = [
    // منابع از طریق شبکه جهانی jsDelivr (باز و پرسرعت در ایران)
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/All_Configs_Sub.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub1.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub2.txt',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/mix',
    'https://fastly.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/base64/mix',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/sub_merge.txt',
    'https://fastly.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/Eternity',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/All_Configs_Sub.txt',
    'https://fastly.jsdelivr.net/gh/mfuu/v2ray@master/v2ray',
    'https://cdn.jsdelivr.net/gh/peasoft/NoMoreWalls@master/list.txt',
    'https://fastly.jsdelivr.net/gh/aiboboxx/v2rayfree@main/v2',
    'https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub',
  ];

  // متد اصلی برای جمع‌آوری همزمان، رمزگشایی و حذف موارد تکراری
  static Future<List<String>> fetchAllConfigs() async {
    final Set<String> uniqueConfigs = {};

    // ارسال درخواست به تمام منابع به صورت موازی برای سرعت بسیار بالا
    await Future.wait(_sources.map((url) async {
      try {
        final response = await http.get(
          Uri.parse(url),
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
          },
        ).timeout(const Duration(seconds: 12));

        if (response.statusCode == 200) {
          String rawData = response.body.trim();

          // اگر محتوا به صورت Base64 کدگذاری شده باشد، آن را رمزگشایی می‌کنیم
          if (!rawData.contains('://')) {
            try {
              final normalized = base64.normalize(rawData.replaceAll(RegExp(r'\s+'), ''));
              rawData = utf8.decode(base64.decode(normalized));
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
      } catch (_) {
        // اگر یکی از منابع پاسخ نداد، بقیه منابع کار خود را ادامه می‌دهند
      }
    }));

    return uniqueConfigs.toList();
  }
}
