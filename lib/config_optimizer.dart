import 'dart:convert';
import 'package:flutter_v2ray/flutter_v2ray.dart';

class ConfigOptimizer {
  static String optimizeConfig(String rawLink, {String? cleanCfIp}) {
    final baseJson = FlutterV2ray.parseFromURL(rawLink).getFullConfiguration();
    try {
      final Map<String, dynamic> cfg =
          Map<String, dynamic>.from(json.decode(baseJson));
      cfg['dns'] = {
        'servers': ['1.1.1.1', '8.8.8.8'],
      };
      return json.encode(cfg);
    } catch (_) {
      return baseJson;
    }
  }
}
