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

  static final List<int> _warpPorts = [2408, 1701, 894, 908, 859, 500, 4500];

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
            port: ep.port,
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

  static Future<String?> _postWithCleanIpClient(String? cleanIp, String jsonBody) async {
    final client = HttpClient();
    client.badCertificateCallback = (cert, host, port) => true;
    client.connectionTimeout = const Duration(seconds: 7);

    if (cleanIp != null && cleanIp.isNotEmpty) {
      client.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) {
        return Socket.startConnect(cleanIp, 443);
      };
    }

    try {
      final request = await client
          .postUrl(Uri.parse('https://api.cloudflareclient.com/v0a2158/reg'))
          .timeout(const Duration(seconds: 8));

      request.headers.set('Content-Type', 'application/json; charset=UTF-8');
      request.headers.set('Accept', 'application/json');
      request.headers.set('User-Agent', 'okhttp/3.12.1');
      request.headers.set('CF-Client-Version', 'a-6.11-2223');

      final bodyBytes = utf8.encode(jsonBody);
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);

      final response = await request.close().timeout(const Duration(seconds: 8));
      final responseText = await response.transform(utf8.decoder).join();
      client.close(force: true);

      if (response.statusCode == 200 && responseText.contains('"config"')) {
        return responseText;
      }
    } catch (_) {
      client.close(force: true);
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
        responseBody = await _postWithCleanIpClient(target.ip, payload);
        if (responseBody != null) break;
      }
      responseBody ??= await _postWithCleanIpClient(null, payload);

      if (responseBody != null) {
        final data = jsonDecode(responseBody);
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
    } catch (_) {}
    return null;
  }

  static Future<List<WarpConfigResult>> generateDedicatedWarpConfigs({
    required Function(String status) onStatus,
  }) async {
    onStatus('مرحله ۱: یافتن آی‌پی‌های تمیز کلودفلر...');
    final cleanTcpIps = await findCleanTcpIps(60);

    onStatus('مرحله ۲: ساخت کلید اختصاصی از کلودفلر...');
    final account = await _registerNewWarpAccount(cleanTcpIps);

    final List<EndpointCandidate> finalEndpoints = cleanTcpIps.isNotEmpty
        ? cleanTcpIps.take(6).toList()
        : [
            EndpointCandidate(ip: '162.159.192.1', port: 2408, ping: 120),
            EndpointCandidate(ip: '188.114.97.3', port: 500, ping: 130),
            EndpointCandidate(ip: '162.159.195.4', port: 859, ping: 135),
          ];

    final List<WarpConfigResult> results = [];

    for (int i = 0; i < finalEndpoints.length; i++) {
      final ip = finalEndpoints[i].ip;
      final port = finalEndpoints[i].port;
      final ping = finalEndpoints[i].ping;

      final String link;
      if (account != null && i % 2 == 0) {
        final privEncoded = Uri.encodeComponent(account.privateKey);
        final pubEncoded = Uri.encodeComponent(account.publicKey);
        final addressEncoded =
            Uri.encodeComponent('${account.v4}/32,${account.v6}/128');
        final remarkEncoded =
            Uri.encodeComponent('WARP-WireGuard-${i + 1}-(${ping}ms)');
        link =
            'wireguard://$privEncoded@$ip:$port?address=$addressEncoded&publickey=$pubEncoded&reserved=${account.reservedCsv}&mtu=1280#$remarkEncoded';
      } else {
        final remarkEncoded =
            Uri.encodeComponent('Hiddify-AntiFilter-WARP-${i + 1}-(${ping}ms)');
        link = 'warp://$ip:$port?ifp=10-20&ifps=40-100&ifpd=5-10#$remarkEncoded';
      }

      results.add(WarpConfigResult(
        warpUri: link,
        cleanIp: ip,
        port: port,
        pingMs: ping,
      ));
    }

    return results;
  }
}
