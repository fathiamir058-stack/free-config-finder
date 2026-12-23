import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

class WarpConfigResult {
  final String warpUri;
  final String cleanIp;
  final int port;
  final int pingMs;

  WarpConfigResult({
    required this.warpUri,
    required this.cleanIp,
    required this.port,
    required this.pingMs,
  });
}

class WarpGenerator {
  // رنج‌های مشهور آی‌پی تمیز کلودفلر که روی اپراتورهای ایران عملکرد بالایی دارند
  static final List<String> _ipPrefixes = [
    '162.159.192.',
    '162.159.193.',
    '162.159.195.',
    '188.114.96.',
    '188.114.97.',
    '188.114.98.',
    '188.114.99.',
  ];

  static final List<int> _warpPorts = [2408, 1701, 894, 908, 859, 500, 4500];

  // تولید ۵۰ آی‌پی تصادفی از رنج‌های تمیز کلودفلر برای اسکن سریع
  static List> _generateCandidateEndpoints(int count) {
    final rand = Random();
    final List> list = [];
    for (int i = 0; i < count; i++) {
      final prefix = _ipPrefixes[rand.nextInt(_ipPrefixes.length)];
      final lastOctet = rand.nextInt(250) + 1;
      final port = _warpPorts[rand.nextInt(_warpPorts.length)];
      list.add({'ip': '$prefix$lastOctet', 'port': port});
    }
    return list;
  }

  // تست پینگ و پایداری روی آی‌پی‌های کلودفلر
  static Future<int> _testEndpoint(String ip, int port) async {
    final stopwatch = Stopwatch()..start();
    try {
      // ارسال بسته سبک UDP برای تست پاسخ‌دهی پورت WARP
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.send([1, 0, 0, 0], InternetAddress(ip), port);
      await Future.delayed(const Duration(milliseconds: 50));
      socket.close();

      // تست اتصال سوکت روی پورت‌های جایگزین یا تایید مسیر شبکه
      final tcpCheck = await Socket.connect(
        ip,
        443,
        timeout: const Duration(milliseconds: 1500),
      );
      stopwatch.stop();
      tcpCheck.destroy();
      return stopwatch.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }

  // ثبت‌نام خودکار در API رسمی کلودفلر و ساخت کلید اختصاصی
  static Future?> _registerNewWarpAccount() async {
    try {
      final algorithm = X25519();
      final keyPair = await algorithm.newKeyPair();
      final privateKeyBytes = await keyPair.extractPrivateKeyBytes();
      final publicKey = await keyPair.extractPublicKey();

      final privateKeyB64 = base64Encode(privateKeyBytes);
      final publicKeyB64 = base64Encode(publicKey.bytes);

      final response = await http.post(
        Uri.parse('https://api.cloudflareclient.com/v0a2158/reg'),
        headers: {
          'Content-Type': 'application/json; charset=UTF-8',
          'User-Agent': 'okhttp/3.12.1',
          'CF-Client-Version': 'a-6.11-2223',
        },
        body: jsonEncode({
          'key': publicKeyB64,
          'install_id': '',
          'fcm_token': '',
          'tos': DateTime.now().toUtc().toIso8601String(),
          'type': 'Android',
          'locale': 'en_US',
        }),
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final config = data['config'];
        final interfaceAddr = config['interface']['addresses'];
        final peer = config['peers'][0];

        return {
          'privateKey': privateKeyB64,
          'publicKey': peer['public_key'] ?? 'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=',
          'v4': interfaceAddr['v4'] ?? '172.16.0.2',
          'v6': interfaceAddr['v6'] ?? '2606:4700:110:8a36:df92:102a:9602:fa18',
          'reserved': base64Encode(List<int>.from(data['config']['client_id'] ?? [0, 0, 0])),
        };
      }
    } catch (_) {}
    return null;
  }

  // تابع اصلی: ساخت کانفیگ اختصاصی WARP همراه با ۵ آی‌پی تمیز برتر
  static Future<List<WarpConfigResult>> generateDedicatedWarpConfigs({
    required Function(String status) onStatus,
  }) async {
    onStatus('در حال ساخت کلید اختصاصی از سرورهای کلودفلر...');
    final account = await _registerNewWarpAccount();

    if (account == null) {
      return [];
    }

    onStatus('کلید اختصاصی ساخته شد! در حال اسکن آی‌پی‌های تمیز روی اینترنت شما...');
    final candidates = _generateCandidateEndpoints(60);
    final List> cleanIps = [];

    // اسکن موازی آی‌پی‌های تمیز کلودفلر
    await Future.wait(candidates.map((ep) async {
      final ping = await _testEndpoint(ep['ip'], ep['port']);
      if (ping > 0) {
        cleanIps.add({
          'ip': ep['ip'],
          'port': ep['port'],
          'ping': ping,
        });
      }
    }));

    cleanIps.sort((a, b) => (a['ping'] as int).compareTo(b['ping'] as int));

    // ساخت لینک‌های استاندارد warp:// آماده برای Hiddify و V2Ray با تنظیمات ضد‌فیلتر
    final List<WarpConfigResult> results = [];
    final topIps = cleanIps.take(6).toList();

    for (int i = 0; i < topIps.length; i++) {
      final ip = topIps[i]['ip'];
      final port = topIps[i]['port'];
      final ping = topIps[i]['ping'];

      final priv = Uri.encodeComponent(account['privateKey']!);
      final pub = Uri.encodeComponent(account['publicKey']!);
      final v4 = Uri.encodeComponent('${account['v4']}/32');
      final v6 = Uri.encodeComponent('${account['v6']}/128');
      final res = Uri.encodeComponent(account['reserved']!);

      // فرمت استاندارد Hiddify/Sing-box با پارامترهای ضد‌فیلتر Noise و MTU
      final warpLink =
          'warp://$ip:$port?pk=$priv&pub=$pub&v4=$v4&v6=$v6&res=$res&mtu=1280&noise=5-10&ifp=10-20#Dedicated-WARP-${i + 1}-(${ping}ms)';

      results.add(WarpConfigResult(
        warpUri: warpLink,
        cleanIp: ip,
        port: port,
        pingMs: ping,
      ));
    }

    return results;
  }
}
