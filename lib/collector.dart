import 'dart:convert';
import 'package:http/http.dart' as http;
import 'security.dart';

class ConfigCollector {
  static int totalScannedRaw = 0;
  static int blockedBySecurity = 0;

  // بیش از ۲۵ منبع پرقدرت و به‌روز (ترکیب CDNهای ضدتحریم و مخازن تخصصی VLESS/Trojan)
  static final List<String> _sources = [
    // منابع تخصصی VLESS و Trojan (پایدارتر از SS)
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/vless.txt',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/trojan.txt',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/vmess.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub1.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub2.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub3.txt',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/vless',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/trojan',
    'https://fastly.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/mix',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/splitted/vless.txt',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/splitted/trojan.txt',
    'https://fastly.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/sub_merge.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Splitted-By-Protocol/vless.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Splitted-By-Protocol/trojan.txt',
    'https://fastly.jsdelivr.net/gh/Epodonios/v2ray-configs@main/All_Configs_Sub.txt',
    'https://cdn.jsdelivr.net/gh/peasoft/NoMoreWalls@master/list.txt',
    'https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub',
    'https://fastly.jsdelivr.net/gh/mfuu/v2ray@master/v2ray',
    'https://cdn.jsdelivr.net/gh/aiboboxx/v2rayfree@main/v2',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/vless',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/trojan',
    'https://cdn.jsdelivr.net/gh/MrPooyaX/VpnsFucking@main/Behzad.txt',
    'https://cdn.jsdelivr.net/gh/MrPooyaX/SansorchiVPN@main/Sub.txt',
    'https://fastly.jsdelivr.net/gh/ircfspace/warpsub@main/export/warp',
    // آینه‌های مستقیم برای زمانی که اینترنت آزاد است
    'https://raw.githubusercontent.com/barry-far/V2ray-Config/main/Splitted-By-Protocol/vless.txt',
    'https://raw.githubusercontent.com/soroushmirzaei/telegram-configs-collector/main/protocols/vless',
  ];

  static Future<List<String>> fetchAllConfigs() async {
    final Set<String> safeUniqueConfigs = {};
    totalScannedRaw = 0;
    blockedBySecurity = 0;

    await Future.wait(_sources.map((url) async {
      try {
        final response = await http.get(
          Uri.parse(url),
          headers: {
            'User-Agent': 'Mozilla/5.0 (Android 14; Mobile)',
          },
        ).timeout(const Duration(seconds: 12));

        if (response.statusCode == 200) {
          String rawData = response.body.trim();

          if (!rawData.contains('://')) {
            try {
              final normalized =
                  base64.normalize(rawData.replaceAll(RegExp(r'\s+'), ''));
              rawData = utf8.decode(base64.decode(normalized));
            } catch (_) {}
          }

          final lines = rawData.split(RegExp(r'\r?\n'));
          for (var line in lines) {
            final cleanLine = line.trim();
            if (cleanLine.startsWith('vless://') ||
                cleanLine.startsWith('vmess://') ||
                cleanLine.startsWith('trojan://') ||
                cleanLine.startsWith('ss://')) {
              totalScannedRaw++;
              // عبور از فیلتر امنیتی قبل از پذیرش
              if (SecurityScanner.isSafeAndValid(cleanLine)) {
                safeUniqueConfigs.add(cleanLine);
              } else {
                blockedBySecurity++;
              }
            }
          }
        }
      } catch (_) {}
    }));

    final resultList = safeUniqueConfigs.toList();
    // بر زدن (Shuffle) لیست برای اینکه هر بار ترکیبی از همه منابع جدید تست شوند
    resultList.shuffle();
    return resultList;
  }
}
