import 'dart:convert';
import 'package:http/http.dart' as http;

class ConfigCollector {
  static String lastError = '';

  static final List<String> _sources = [
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub1.txt',
    'https://cdn.jsdelivr.net/gh/barry-far/V2ray-Config@main/Sub2.txt',
    'https://cdn.jsdelivr.net/gh/yebekhe/TVC@main/subscriptions/xray/normal/mix',
    'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/sub/sub_merge.txt',
    'https://cdn.jsdelivr.net/gh/Epodonios/v2ray-configs@main/All_Configs_Sub.txt',
    'https://cdn.jsdelivr.net/gh/peasoft/NoMoreWalls@master/list.txt',
    'https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub',
    'https://raw.githubusercontent.com/barry-far/V2ray-Config/main/Sub1.txt',
    'https://raw.githubusercontent.com/yebekhe/TVC/main/subscriptions/xray/normal/mix',
  ];

  static Future<List<String>> fetchAllConfigs() async {
    final Set<String> uniqueConfigs = {};
    lastError = '';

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
              final normalized = base64.normalize(rawData.replaceAll(RegExp(r'\s+'), ''));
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
              uniqueConfigs.add(cleanLine);
            }
          }
        } else {
          lastError = 'HTTP ${response.statusCode}';
        }
      } catch (e) {
        lastError = e.toString();
      }
    }));

    return uniqueConfigs.toList();
  }
}
