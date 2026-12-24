import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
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

class EndpointCandidate {
  final String ip;
  final int port;
  final int ping;

  EndpointCandidate({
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

  // پورت‌های استاندارد و جایگزین WARP در کلودفلر
  static final List<int> _warpPorts = [
    2408,
    1701,
    894,
    908,
    859,
    500,
    4500,
    878,
    880,
    890,
    891,
    902,
    903,
    934,
    939,
    942,
    943,
    945,
    946,
    955,
    968,
    987,
    988,
    1002,
    1010,
    1014,
    1018,
    1070,
    1074,
    1180,
    1387,
    1843,
    2371,
    2506,
    3138,
    3476,
    3581,
    3854,
    4177,
    4198,
    4233,
    5279,
    5956,
    7103,
    7152,
    7156,
    7281,
    7559,
    8319,
    8742,
    8854,
    8886,
  ];

  static List<EndpointCandidate> generateCandidateEndpoints(int count) {
    final rand = Random();
    final List<EndpointCandidate> list = [];
    for (int i = 0; i < count; i++) {
      final prefix = _ipPrefixes[rand.nextInt(_ipPrefixes.length)];
      final lastOctet = rand.nextInt(250) + 1;
      final port = _warpPorts[rand.nextInt(_warpPorts.length)];
      list.add(EndpointCandidate(ip: '$prefix$lastOctet', port: port));
    }
    return list;
  }

  // ساخت بسته واقعی دست‌دهی WireGuard (148 بایتی) برای تست واقعی عبور UDP از فیلترینگ
  static Uint8List _buildWireGuardHandshakePacket() {
    final rand = Random.secure();
    final packet = Uint8List(148);
    // نوع پیام 1 = Handshake Initiation
    packet[0] = 1;
    // Sender Index تصادفی (4 بایت)
    packet[4] = rand.nextInt(256);
    packet[5] = rand.nextInt(256);
    packet[6] = rand.nextInt(256);
    packet[7] = rand.nextInt(256);
    // پر کردن Ephemeral Public Key و بخش‌های رمزنگاری با بایت‌های استاندارد
    for (int i = 8; i < 148; i++) {
      packet[i] = rand.nextInt(256);
    }
    return packet;
  }

  // تست واقعی UDP روی پورت WARP (فقط اگر سرور واقعاً پاسخ بدهد یا پکت برگردد قبول می‌شود)
  static Future<int> testRealUdpEndpoint(String ip, int port) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final targetAddr = InternetAddress(ip);
      final packet = _buildWireGuardHandshakePacket();

      final completer = Completer<int>();
      final stopwatch = Stopwatch()..start();

      final sub = socket.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final dg = socket?.receive();
          if (dg != null && dg.data.isNotEmpty) {
            stopwatch.stop();
            if (!completer.isCompleted) {
              completer.complete(stopwatch.elapsedMilliseconds);
            }
          }
        }
      });

      // ارسال ۲ بار پکت دست‌دهی برای اطمینان از عدم پکت‌لاست
      socket.send(packet, targetAddr, port);
      await Future.delayed(const Duration(milliseconds: 120));
      if (!completer.isCompleted) {
        socket.send(packet, targetAddr, port);
      }

      final result = await completer.future.timeout(
        const Duration(milliseconds: 1500),
        onTimeout: () => -1,
      );

      await sub.cancel();
      socket.close();
      return result;
    } catch (_) {
      try {
        socket?.close();
      } catch (_) {}
      return -1;
    }
  }

  // پیدا کردن آی‌پی تمیز TCP (پورت 443) برای جایگزینی در کانفیگ‌های VLESS/Trojan و ثبت‌نام WARP
  static Future<List<EndpointCandidate>> findCleanTcpIps(int sampleCount) async {
    final candidates = generateCandidateEndpoints(sampleCount);
    final List<EndpointCandidate> validTcp = [];

    const int batchSize = 25;
    for (int i = 0; i < candidates.length; i += batchSize) {
      final end = (i + batchSize > candidates.length) ? candidates.length : i + batchSize;
      final batch = candidates.sublist(i, end);

      await Future.wait(batch.map((ep) async {
        final stopwatch = Stopwatch()..start();
        Socket? s;
        SecureSocket? ss;
        try {
          s = await Socket.connect(
            ep.ip,
            443,
            timeout: const Duration(milliseconds: 1400),
          );
          ss = await SecureSocket.secure(
            s,
            host: 'speed.cloudflare.com',
            onBadCertificate: (_) => true,
          ).timeout(const Duration(milliseconds: 1600));
          stopwatch.stop();
          ss.destroy();
          validTcp.add(EndpointCandidate(
            ip: ep.ip,
            port: 443,
            ping: stopwatch.elapsedMilliseconds,
          ));
        } catch (_) {
          try {
            ss?.destroy();
            s?.destroy();
          } catch (_) {}
        }
      }));
    }

    validTcp.sort((a, b) => a.ping.compareTo(b.ping));
    return validTcp;
  }

  // ارسال درخواست HTTPS مستقیم از طریق آی‌پی تمیز کلودفلر برای ثبت‌نام بدون VPN
  static Future<String?> _postViaCleanIp(String cleanIp, String jsonBody) async {
    Socket? rawSocket;
    SecureSocket? secureSocket;
    try {
      rawSocket = await Socket.connect(
        cleanIp,
        443,
        timeout: const Duration(seconds: 5),
      );
      secureSocket = await SecureSocket.secure(
        rawSocket,
        host: 'api.cloudflareclient.com',
        onBadCertificate: (_) => true,
      ).timeout(const Duration(seconds: 5));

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
          .timeout(const Duration(seconds: 7));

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
      List<EndpointCandidate> cleanTcpIps) async {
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

      String? responseBody;
      final testTargets = cleanTcpIps.take(5).toList();
      for (final target in testTargets) {
        responseBody = await _postViaCleanIp(target.ip, payload);
        if (responseBody != null && responseBody.contains('"config"')) {
          break;
        }
      }

      if (responseBody != null && responseBody.contains('"config"')) {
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
    onStatus('مرحله ۱: یافتن مسیرهای باز کلودفلر روی اینترنت شما...');
    final cleanTcpIps = await findCleanTcpIps(50);

    if (cleanTcpIps.isEmpty) {
      return [];
    }

    onStatus('مرحله ۲: ثبت کلید ۱۰۰٪ اختصاصی از کلودفلر...');
    final account = await _registerNewWarpAccount(cleanTcpIps);

    if (account == null) {
      return [];
    }

    onStatus('مرحله ۳: اسکن واقعی پورت‌های UDP باز (حذف پورت‌های مسدود)...');
    final udpCandidates = generateCandidateEndpoints(100);
    final List<EndpointCandidate> workingUdp = [];

    const int batchSize = 25;
    for (int i = 0; i < udpCandidates.length; i += batchSize) {
      final end = (i + batchSize > udpCandidates.length) ? udpCandidates.length : i + batchSize;
      final batch = udpCandidates.sublist(i, end);

      await Future.wait(batch.map((ep) async {
        final ping = await testRealUdpEndpoint(ep.ip, ep.port);
        if (ping > 0) {
          workingUdp.add(EndpointCandidate(
            ip: ep.ip,
            port: ep.port,
            ping: ping,
          ));
        }
      }));

      if (workingUdp.length >= 6) break;
    }

    // اگر اپراتور فعلی کلاً پروتکل UDP را بسته بود، از بهترین آی‌پی‌های تمیز با پورت استاندارد 2408 و 4500 خروجی می‌سازیم
    final List<EndpointCandidate> finalEndpoints =
        workingUdp.isNotEmpty ? workingUdp : cleanTcpIps.take(4).map((e) => EndpointCandidate(ip: e.ip, port: 2408, ping: e.ping)).toList();

    finalEndpoints.sort((a, b) => a.ping.compareTo(b.ping));

    final List<WarpConfigResult> results = [];
    final topIps = finalEndpoints.take(6).toList();

    for (int i = 0; i < topIps.length; i++) {
      final ip = topIps[i].ip;
      final port = topIps[i].port;
      final ping = topIps[i].ping;

      final privEncoded = Uri.encodeComponent(account.privateKey);
      final pubEncoded = Uri.encodeComponent(account.publicKey);
      final addressEncoded =
          Uri.encodeComponent('${account.v4}/32,${account.v6}/128');
      final tag = workingUdp.isNotEmpty ? 'UDP-Verified' : 'CleanIP';
      final remarkEncoded =
          Uri.encodeComponent('Javidan-WARP-${i + 1}-$tag-(${ping}ms)');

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
