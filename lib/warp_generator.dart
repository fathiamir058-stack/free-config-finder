import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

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

class _EndpointCandidate {
  final String ip;
  final int port;
  final int ping;

  _EndpointCandidate({
    required this.ip,
    required this.port,
    this.ping = -1,
  });
}

class _WarpAccountData {
  final String privateKey;
  final String publicKey;
  final String v4;
  final String v6;
  final String reservedCsv;

  _WarpAccountData({
    required this.privateKey,
    required this.publicKey,
    required this.v4,
    required this.v6,
    required this.reservedCsv,
  });
}

class WarpGenerator {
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

  static List<_EndpointCandidate> _generateCandidateEndpoints(int count) {
    final rand = Random();
    final List<_EndpointCandidate> list = [];
    for (int i = 0; i < count; i++) {
      final prefix = _ipPrefixes[rand.nextInt(_ipPrefixes.length)];
      final lastOctet = rand.nextInt(250) + 1;
      final port = _warpPorts[rand.nextInt(_warpPorts.length)];
      list.add(_EndpointCandidate(ip: '$prefix$lastOctet', port: port));
    }
    return list;
  }

  static Future<int> _testEndpoint(String ip, int port) async {
    final stopwatch = Stopwatch()..start();
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.send([1, 0, 0, 0], InternetAddress(ip), port);
      await Future.delayed(const Duration(milliseconds: 40));
      socket.close();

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

  // ارسال درخواست HTTPS مستقیم از طریق آی‌پی تمیز کلودفلر برای دور زدن فیلترینگ بدون نیاز به VPN
  static Future<String?> _postViaCleanIp(String cleanIp, String jsonBody) async {
    Socket? rawSocket;
    SecureSocket? secureSocket;
    try {
      rawSocket = await Socket.connect(
        cleanIp,
        443,
        timeout: const Duration(seconds: 6),
      );
      secureSocket = await SecureSocket.secure(
        rawSocket,
        host: 'api.cloudflareclient.com',
        onBadCertificate: (_) => true,
      ).timeout(const Duration(seconds: 6));

      final bodyBytes = utf8.encode(jsonBody);
      final requestHeader = StringBuffer()
        ..writeln('POST /v0a2158/reg HTTP/1.1')
        ..writeln('Host: api.cloudflareclient.com')
        ..writeln('User-Agent: okhttp/3.12.1')
        ..writeln('CF-Client-Version: a-6.11-2223')
        ..writeln('Content-Type: application/json; charset=UTF-8')
        ..writeln('Content-Length: ${bodyBytes.length}')
        ..writeln('Connection: close')
        ..writeln();

      secureSocket.write(requestHeader.toString());
      secureSocket.add(bodyBytes);
      await secureSocket.flush();

      final responseBytes = await secureSocket
          .fold<List<int>>([], (prev, element) => prev..addAll(element))
          .timeout(const Duration(seconds: 8));

      secureSocket.destroy();
      final fullResponse = utf8.decode(responseBytes, allowMalformed: true);
      final splitIndex = fullResponse.indexOf('\r\n\r\n');
      if (splitIndex != -1) {
        return fullResponse.substring(splitIndex + 4).trim();
      }
    } catch (_) {
      try {
        secureSocket?.destroy();
        rawSocket?.destroy();
      } catch (_) {}
    }
    return null;
  }

  static Future<_WarpAccountData?> _registerNewWarpAccount(
      List<_EndpointCandidate> cleanIps) async {
    try {
      final algorithm = X25519();
      final keyPair = await algorithm.newKeyPair();
      final privateKeyBytes = await keyPair.extractPrivateKeyBytes();
      final publicKey = await keyPair.extractPublicKey();

      final privateKeyB64 = base64Encode(privateKeyBytes);
      final publicKeyB64 = base64Encode(publicKey.bytes);

      final payload = jsonEncode({
        'key': publicKeyB64,
        'install_id': '',
        'fcm_token': '',
        'tos': DateTime.now().toUtc().toIso8601String(),
        'type': 'Android',
        'locale': 'en_US',
      });

      // تلاش برای ثبت‌نام از طریق ۳ آی‌پی تمیز برتر (بدون نیاز به VPN)
      String? responseBody;
      final testTargets = cleanIps.take(4).toList();
      for (final target in testTargets) {
        responseBody = await _postViaCleanIp(target.ip, payload);
        if (responseBody != null && responseBody.contains('"config"')) {
          break;
        }
      }

      if (responseBody != null && responseBody.contains('"config"')) {
        // استخراج بخش خالص JSON در صورت وجود طول Chunked
        final jsonStart = responseBody.indexOf('{');
        final jsonEnd = responseBody.lastIndexOf('}');
        if (jsonStart != -1 && jsonEnd != -1 && jsonEnd > jsonStart) {
          final pureJson = responseBody.substring(jsonStart, jsonEnd + 1);
          final data = jsonDecode(pureJson);
          final config = data['config'];
          final interfaceAddr = config['interface']['addresses'];
          final peer = config['peers'][0];
          final rawClientId = config['client_id'];

          String reservedCsv = '0,0,0';
          if (rawClientId is List && rawClientId.length >= 3) {
            final b0 = int.tryParse(rawClientId[0].toString()) ?? 0;
            final b1 = int.tryParse(rawClientId[1].toString()) ?? 0;
            final b2 = int.tryParse(rawClientId[2].toString()) ?? 0;
            reservedCsv = '$b0,$b1,$b2';
          }

          return _WarpAccountData(
            privateKey: privateKeyB64,
            publicKey: peer['public_key']?.toString() ??
                'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=',
            v4: interfaceAddr['v4']?.toString() ?? '172.16.0.2',
            v6: interfaceAddr['v6']?.toString() ??
                '2606:4700:110:8a36:df92:102a:9602:fa18',
            reservedCsv: reservedCsv,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<List<WarpConfigResult>> generateDedicatedWarpConfigs({
    required Function(String status) onStatus,
  }) async {
    onStatus('مرحله ۱: اسکن آی‌پی‌های تمیز کلودفلر روی اینترنت شما...');
    final candidates = _generateCandidateEndpoints(60);
    final List<_EndpointCandidate> cleanIps = [];

    await Future.wait(candidates.map((ep) async {
      final ping = await _testEndpoint(ep.ip, ep.port);
      if (ping > 0) {
        cleanIps.add(_EndpointCandidate(
          ip: ep.ip,
          port: ep.port,
          ping: ping,
        ));
      }
    }));

    if (cleanIps.isEmpty) {
      return [];
    }

    cleanIps.sort((a, b) => a.ping.compareTo(b.ping));

    onStatus('مرحله ۲: ساخت کلید ۱۰۰٪ اختصاصی از طریق آی‌پی تمیز (بدون VPN)...');
    final account = await _registerNewWarpAccount(cleanIps);

    if (account == null) {
      return [];
    }

    final List<WarpConfigResult> results = [];
    final topIps = cleanIps.take(6).toList();

    for (int i = 0; i < topIps.length; i++) {
      final ip = topIps[i].ip;
      final port = topIps[i].port;
      final ping = topIps[i].ping;

      final privEncoded = Uri.encodeComponent(account.privateKey);
      final pubEncoded = Uri.encodeComponent(account.publicKey);
      final addressEncoded =
          Uri.encodeComponent('${account.v4}/32,${account.v6}/128');
      final remarkEncoded =
          Uri.encodeComponent('Dedicated-WARP-${i + 1}-(${ping}ms)');

      // فرمت استاندارد جهانی wireguard:// مورد تایید ۱۰۰٪ V2RayNG و Hiddify
      final wgLink =
          'wireguard://$privEncoded@$ip:$port?address=$addressEncoded&publickey=$pubEncoded&reserved=${account.reservedCsv}&mtu=1280#$remarkEncoded';

      results.add(WarpConfigResult(
        warpUri: wgLink,
        cleanIp: ip,
        port: port,
        pingMs: ping,
      ));
    }

    return results;
  }
}
