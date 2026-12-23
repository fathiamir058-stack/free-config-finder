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
  final String reserved;

  _WarpAccountData({
    required this.privateKey,
    required this.publicKey,
    required this.v4,
    required this.v6,
    required this.reserved,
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
      await Future.delayed(const Duration(milliseconds: 50));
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

  static Future<_WarpAccountData?> _registerNewWarpAccount() async {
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
        final rawClientId = config['client_id'];
        final List<int> clientBytes = rawClientId is List
            ? rawClientId.map((e) => int.tryParse(e.toString()) ?? 0).toList()
            : [0, 0, 0];

        return _WarpAccountData(
          privateKey: privateKeyB64,
          publicKey: peer['public_key']?.toString() ??
              'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=',
          v4: interfaceAddr['v4']?.toString() ?? '172.16.0.2',
          v6: interfaceAddr['v6']?.toString() ??
              '2606:4700:110:8a36:df92:102a:9602:fa18',
          reserved: base64Encode(clientBytes),
        );
      }
    } catch (_) {}
    return null;
  }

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

    cleanIps.sort((a, b) => a.ping.compareTo(b.ping));

    final List<WarpConfigResult> results = [];
    final topIps = cleanIps.take(6).toList();

    for (int i = 0; i < topIps.length; i++) {
      final ip = topIps[i].ip;
      final port = topIps[i].port;
      final ping = topIps[i].ping;

      final priv = Uri.encodeComponent(account.privateKey);
      final pub = Uri.encodeComponent(account.publicKey);
      final v4 = Uri.encodeComponent('${account.v4}/32');
      final v6 = Uri.encodeComponent('${account.v6}/128');
      final res = Uri.encodeComponent(account.reserved);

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
