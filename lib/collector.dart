import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'security.dart';

class ConfigCollector {
  static int totalScannedRaw = 0;
  static int blockedBySecurity = 0;
  static int activeSourcesUsed = 0;

  // استخر ۱۰۰ منبع متنوع و فعال (VLESS, Trojan, VMess, SS) از طریق CDNهای ضدتحریم و آینه‌های مستقیم
  static final List<String> _sourcePool = [
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/vless.txt',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/trojan.txt',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/vmess.txt',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Splitted-By-Protocol/ss.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub1.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub2.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub3.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub4.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub5.txt',
    'https://fastly.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub6.txt',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/vless',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/trojan',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/vmess',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/reality',
    'https://fastly.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/mix',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/splitted/vless.txt',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/splitted/trojan.txt',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/splitted/vmess.txt',
    'https://fastly.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/sub_merge.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Splitted-By-Protocol/vless.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Splitted-By-Protocol/trojan.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Splitted-By-Protocol/vmess.txt',
    'https://fastly.jsdelivr.net/gh/Epodonios/v2ray-configs@main/All_Configs_Sub.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Sub1.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Sub2.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Sub3.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Sub4.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/Sub5.txt',
    'https://cdn.jsdelivr.net/gh/peasoft/NoMoreWalls@master/list.txt',
    'https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub',
    'https://fastly.jsdelivr.net/gh/mfuu/v2ray@master/v2ray',
    'https://cdn.jsdelivr.net/gh/aiboboxx/v2rayfree@main/v2',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/vless',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/trojan',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/vmess',
    'https://fastly.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/protocols/reality',
    'https://cdn.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/networks/ws',
    'https://cdn.jsdelivr.net/gh/soroushmirzaei/telegram-configs-collector@main/networks/grpc',
    'https://cdn.jsdelivr.net/gh/MrPooyaX/VpnsFucking@main/Behzad.txt',
    'https://cdn.jsdelivr.net/gh/MrPooyaX/SansorchiVPN@main/Sub.txt',
    'https://cdn.jsdelivr.net/gh/Leon406/SubCrawler@main/sub/share/vless',
    'https://cdn.jsdelivr.net/gh/Leon406/SubCrawler@main/sub/share/tr',
    'https://cdn.jsdelivr.net/gh/Leon406/SubCrawler@main/sub/share/v2',
    'https://fastly.jsdelivr.net/gh/AlienVPN402/AlienVPN402-Subscribe-Servers@main/index.html',
    'https://cdn.jsdelivr.net/gh/MahsaNetConfigTopic/config@main/xray_final.txt',
    'https://fastly.jsdelivr.net/gh/NiREvil/vless@main/sub/SSTime',
    'https://cdn.jsdelivr.net/gh/lagzian/SS-Collector@main/mix/clash.yaml',
    'https://cdn.jsdelivr.net/gh/lagzian/SS-Collector@main/VLESS/vless.txt',
    'https://cdn.jsdelivr.net/gh/lagzian/SS-Collector@main/Trojan/trojan.txt',
    'https://cdn.jsdelivr.net/gh/lagzian/SS-Collector@main/VMESS/vmess.txt',
    'https://fastly.jsdelivr.net/gh/AzadNetCH/Clash@main/AzadNet_META_IRAN-Direct.yml',
    'https://cdn.jsdelivr.net/gh/AzadNetCH/Clash@main/V2Ray.txt',
    'https://cdn.jsdelivr.net/gh/iranramona/Free-V2ray-Configs@main/Sub1.txt',
    'https://cdn.jsdelivr.net/gh/iranramona/Free-V2ray-Configs@main/Sub2.txt',
    'https://cdn.jsdelivr.net/gh/iranramona/Free-V2ray-Configs@main/Sub3.txt',
    'https://fastly.jsdelivr.net/gh/ts-sf/fly@main/v2',
    'https://cdn.jsdelivr.net/gh/ermaozi/get_subscribe@main/subscribe/v2ray.txt',
    'https://fastly.jsdelivr.net/gh/vveg26/free_proxy@main/dist/v2ray.config.txt',
    'https://cdn.jsdelivr.net/gh/w1770946466/Auto_proxy@main/Long_term_subscription_num',
    'https://cdn.jsdelivr.net/gh/LalatinaHub/Mineral@master/result/nodes',
    'https://fastly.jsdelivr.net/gh/ZywChannel/free@main/sub',
    'https://cdn.jsdelivr.net/gh/V2RayRoot/V2RayConfig@main/Config/vless.txt',
    'https://cdn.jsdelivr.net/gh/V2RayRoot/V2RayConfig@main/Config/trojan.txt',
    'https://cdn.jsdelivr.net/gh/V2RayRoot/V2RayConfig@main/Config/vmess.txt',
    'https://fastly.jsdelivr.net/gh/darknessm427/V2ray-Sub-Collector@main/Sub.txt',
    'https://cdn.jsdelivr.net/gh/Surfboardv2ray/TGParse@main/splitted/vless',
    'https://cdn.jsdelivr.net/gh/Surfboardv2ray/TGParse@main/splitted/trojan',
    'https://cdn.jsdelivr.net/gh/Surfboardv2ray/TGParse@main/splitted/vmess',
    'https://fastly.jsdelivr.net/gh/Surfboardv2ray/Proxy-sorter@main/submerge/converted.txt',
    'https://cdn.jsdelivr.net/gh/Kwinshadow/TelegramV2rayCollector@main/sublinks/vless.txt',
    'https://cdn.jsdelivr.net/gh/Kwinshadow/TelegramV2rayCollector@main/sublinks/trojan.txt',
    'https://cdn.jsdelivr.net/gh/Kwinshadow/TelegramV2rayCollector@main/sublinks/vmess.txt',
    'https://fastly.jsdelivr.net/gh/MhdiTaheri/V2rayCollector_Py@main/sub/Mix/mix.txt',
    'https://cdn.jsdelivr.net/gh/MhdiTaheri/V2rayCollector@main/sub/vless',
    'https://cdn.jsdelivr.net/gh/MhdiTaheri/V2rayCollector@main/sub/trojan',
    'https://cdn.jsdelivr.net/gh/MhdiTaheri/V2rayCollector@main/sub/vmess',
    'https://fastly.jsdelivr.net/gh/youfoundamin/V2rayCollector@main/mixed_tested.txt',
    'https://cdn.jsdelivr.net/gh/youfoundamin/V2rayCollector@main/vless_tested.txt',
    'https://cdn.jsdelivr.net/gh/youfoundamin/V2rayCollector@main/trojan_tested.txt',
    'https://cdn.jsdelivr.net/gh/SamanGho/v2ray_collector@main/v2tel_links1.txt',
    'https://cdn.jsdelivr.net/gh/SamanGho/v2ray_collector@main/v2tel_links2.txt',
    'https://fastly.jsdelivr.net/gh/hamedcode/port-based-v2ray-configs@main/sub/vless.txt',
    'https://fastly.jsdelivr.net/gh/hamedcode/port-based-v2ray-configs@main/sub/trojan.txt',
    'https://cdn.jsdelivr.net/gh/shabane/kamaji@master/hub/b64/merged.txt',
    'https://cdn.jsdelivr.net/gh/mortezaBashsiz/CFScanner@main/config/ClientConfig/vless.txt',
    'https://fastly.jsdelivr.net/gh/arshiacomplus/v2rayExtractor@main/vless.html',
    'https://fastly.jsdelivr.net/gh/arshiacomplus/v2rayExtractor@main/trojan.html',
    'https://cdn.jsdelivr.net/gh/liketolivefree/kobabi@main/sub.txt',
    'https://cdn.jsdelivr.net/gh/coldwater-10/V2Ray-Config-Plus@main/Sub.txt',
    'https://fastly.jsdelivr.net/gh/ndsphong/proxy-list@main/v2ray.txt',
    'https://cdn.jsdelivr.net/gh/hkaa0/permalink@main/proxy/V2ray',
    'https://cdn.jsdelivr.net/gh/B3H1Z/V2Ray-Configs@main/Sub1.txt',
    'https://cdn.jsdelivr.net/gh/B3H1Z/V2Ray-Configs@main/Sub2.txt',
    'https://fastly.jsdelivr.net/gh/Parsashonam/V2ray-Config@main/All_Configs_Sub.txt',
    'https://cdn.jsdelivr.net/gh/amirparsa-gh/V2ray-Configs@main/Sub1.txt',
    'https://raw.githubusercontent.com/barry-far/V2ray-Config/main/Splitted-By-Protocol/vless.txt',
    'https://raw.githubusercontent.com/yebekhe/TVC/main/subscriptions/xray/normal/vless',
    'https://raw.githubusercontent.com/soroushmirzaei/telegram-configs-collector/main/protocols/vless',
    'https://raw.githubusercontent.com/MahsaNetConfigTopic/config/main/xray_final.txt',
    'https://raw.githubusercontent.com/Epodonios/v2ray-configs/main/Splitted-By-Protocol/vless.txt',
  ];

  static Future<List<String>> fetchAllConfigs({
    List<String> customSources = const [],
  }) async {
    final Set<String> safeUniqueConfigs = {};
    totalScannedRaw = 0;
    blockedBySecurity = 0;

    // نمونه‌برداری هوشمند: انتخاب ۲۲ منبع تصادفی از استخر ۱۰۰ تایی + تمام منابع سفارشی کاربر
    final shuffledPool = List<String>.from(_sourcePool)..shuffle(Random());
    final selectedPool = shuffledPool.take(22).toList();
    final finalTargets = <String>{...customSources, ...selectedPool}.toList();
    activeSourcesUsed = finalTargets.length;

    await Future.wait(finalTargets.map((url) async {
      try {
        final response = await http.get(
          Uri.parse(url),
          headers: {
            'User-Agent': 'Mozilla/5.0 (Android 14; Mobile)',
          },
        ).timeout(const Duration(seconds: 11));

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
