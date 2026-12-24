import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'security.dart';

class ConfigCollector {
  static int totalScannedRaw = 0;
  static int blockedBySecurity = 0;
  static int activeSourcesUsed = 0;

  static final List<String> _sourcePool = [
    'https://raw.githubusercontent.com/mahsanet/MahsaFreeConfig/main/mci/sub_1.txt',
    'https://raw.githubusercontent.com/mahsanet/MahsaFreeConfig/main/mtn/sub_1.txt',
    'https://raw.githubusercontent.com/soroushmirzaei/telegram-configs-collector/main/protocols/reality',
    'https://raw.githubusercontent.com/soroushmirzaei/telegram-configs-collector/main/protocols/vless',
    'https://raw.githubusercontent.com/soroushmirzaei/telegram-configs-collector/main/protocols/trojan',
    'https://raw.githubusercontent.com/yebekhe/TVC/main/subscriptions/xray/normal/reality',
    'https://raw.githubusercontent.com/yebekhe/TVC/main/subscriptions/xray/normal/vless',
    'https://raw.githubusercontent.com/barry-far/V2ray-Config/main/Splitted-By-Protocol/vless.txt',
    'https://raw.githubusercontent.com/barry-far/V2ray-Config/main/Splitted-By-Protocol/trojan.txt',
    'https://raw.githubusercontent.com/Epodonios/v2ray-configs/main/Splitted-By-Protocol/vless.txt',
    'https://raw.githubusercontent.com/mahdibland/V2RayAggregator/master/sub/splitted/vless.txt',
    'https://raw.githubusercontent.com/Surfboardv2ray/TGParse/main/splitted/vless',
  ];

  static Future<String> _fastFetch(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3)
      ..badCertificateCallback = (_, __, ___) => true;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 3));
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0');
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return '';
      final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b)).timeout(const Duration(seconds: 3));
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return '';
    } finally {
      client.close(force: true);
    }
  }

  static List<String> _extractLinks(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return [];
    if (!text.contains('://')) {
      try {
        final norm = base64.normalize(text.replaceAll(RegExp(r'\s+'), ''));
        text = utf8.decode(base64Decode(norm), allowMalformed: true);
      } catch (_) {}
    }
    return text
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.startsWith('vless://') || e.startsWith('trojan://') || e.startsWith('vmess://') || e.startsWith('ss://'))
        .toList();
  }

  static Future<List<String>> fetchAllConfigs({
    List<String> customSources = const [],
  }) async {
    final Set<String> safeUnique = {};
    totalScannedRaw = 0;
    blockedBySecurity = 0;

    final pool = List<String>.from(_sourcePool)..shuffle(Random());
    final targets = <String>{...customSources, ...pool.take(10)}.toList();
    activeSourcesUsed = targets.length;

    final results = await Future.wait(targets.map((url) async {
      var body = await _fastFetch(url);
      if (body.isEmpty && url.startsWith('https://raw.githubusercontent.com/')) {
        final mirror = url.replaceFirst('https://raw.githubusercontent.com/', 'https://raw.gitmirror.com/');
        body = await _fastFetch(mirror);
      }
      return _extractLinks(body);
    }));

    for (final list in results) {
      for (final link in list) {
        totalScannedRaw++;
        if (SecurityScanner.isSafeAndValid(link)) {
          safeUnique.add(link);
        } else {
          blockedBySecurity++;
        }
      }
    }
    return safeUnique.toList();
  }
}
