import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'security.dart';

class ConfigCollector {
  static int totalScannedRaw = 0;
  static int blockedBySecurity = 0;
  static int activeSourcesUsed = 0;

  static final List<String> _sourcePool = [
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/reality',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/vless',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/trojan',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/vless.txt',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/trojan.txt',
    'https://cdn.jsdelivr.net/gh/MahsaNetConfigTopic/config@main/xray_final.txt',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/reality',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/vless',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/trojan',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/splitted/vless.txt',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/splitted/trojan.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Splitted-By-Protocol/vless.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Splitted-By-Protocol/trojan.txt',
    'https://fastly.jsdelivr.net/gh/NiREvil/vless@main/sub/SSTime',
    'https://fastly.jsdelivr.net/gh/youfoundamin/V2rayCollector@main/vless_tested.txt',
    'https://cdn.jsdelivr.net/gh/youfoundamin/V2rayCollector@main/trojan_tested.txt',
    'https://cdn.jsdelivr.net/gh/MhdiTaheri/V2rayCollector@main/sub/vless',
    'https://cdn.jsdelivr.net/gh/MhdiTaheri/V2rayCollector@main/sub/trojan',
    'https://cdn.jsdelivr.net/gh/Kwinshadow/TelegramV2rayCollector@main/sublinks/vless.txt',
    'https://cdn.jsdelivr.net/gh/Surfboardv2ray/TGParse@main/splitted/vless',
    'https://cdn.jsdelivr.net/gh/V2RayRoot/V2RayConfig@main/Config/vless.txt',
    'https://cdn.jsdelivr.net/gh/iranramona/Free-V2ray-Configs@main/Sub1.txt',
    'https://cdn.jsdelivr.net/gh/amirparsa-gh/V2ray-Configs@main/Sub1.txt',
    'https://fastly.jsdelivr.net/gh/hamedcode/port-based-v2ray-configs@main/sub/vless.txt',
    'https://cdn.jsdelivr.net/gh/Leon406/SubCrawler@main/sub/share/vless',
    'https://cdn.jsdelivr.net/gh/MrPooyaX/SansorchiVPN@main/Sub.txt',
    'https://cdn.jsdelivr.net/gh/peasoft/NoMoreWalls@master/list.txt',
    'https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub',
  ];

  static Future<List<String>> fetchAllConfigs({
    List<String> customSources = const [],
  }) async {
    final Set<String> safeUniqueConfigs = {};
    totalScannedRaw = 0;
    blockedBySecurity = 0;

    final shuffledPool = List<String>.from(_sourcePool)..shuffle(Random());
    final selectedPool = shuffledPool.take(14).toList();
    final finalTargets = <String>{...customSources, ...selectedPool}.toList();
    activeSourcesUsed = finalTargets.length;

    await Future.wait(finalTargets.map((url) async {
      try {
        final response = await http.get(
          Uri.parse(url),
          headers: {'User-Agent': 'Mozilla/5.0 (Android 14; Mobile)'},
        ).timeout(const Duration(seconds: 7));

        if (response.statusCode == 200) {
          String rawData =
              utf8.decode(response.bodyBytes, allowMalformed: true).trim();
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
                cleanLine.startsWith('trojan://') ||
                cleanLine.startsWith('vmess://') ||
                cleanLine.startsWith('ss://')) {
              totalScannedRaw++;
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
    resultList.shuffle();
    return resultList;
  }
}
