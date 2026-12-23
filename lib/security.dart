import 'dart:convert';

class SecurityScanner {
  // بررسی امنیتی و سلامت ساختاری کانفیگ قبل از تست شبکه
  static bool isSafeAndValid(String link) {
    final trimmed = link.trim();

    // ۱. بررسی طول منطقی لینک (لینک‌های خیلی کوتاه خراب و خیلی بلند مشکوک به سرریز هستند)
    if (trimmed.length < 25 || trimmed.length > 4000) return false;

    // ۲. جلوگیری از کاراکترهای کنترلی یا اسکریپت‌های تزریقی
    if (trimmed.contains('<script') ||
        trimmed.contains('javascript:') ||
        trimmed.contains('\u0000')) {
      return false;
    }

    try {
      if (trimmed.startsWith('vmess://')) {
        final b64 = trimmed.substring(8).trim();
        final decoded = utf8.decode(base64.decode(base64.normalize(b64)));
        final jsonMap = json.decode(decoded);
        if (jsonMap is! Map) return false;

        final host = jsonMap['add']?.toString().trim() ?? '';
        final port = int.tryParse(jsonMap['port']?.toString() ?? '') ?? 0;
        final id = jsonMap['id']?.toString().trim() ?? '';

        if (!_isValidHost(host) || !_isValidPort(port) || id.length < 10) {
          return false;
        }
        return true;
      } else if (trimmed.startsWith('vless://') ||
          trimmed.startsWith('trojan://') ||
          trimmed.startsWith('ss://')) {
        final uri = Uri.parse(trimmed);
        if (!_isValidHost(uri.host) || !_isValidPort(uri.port)) {
          return false;
        }
        // بررسی وجود شناسه کاربر (UUID یا پسورد)
        if (uri.userInfo.isEmpty) return false;
        return true;
      }
    } catch (_) {
      return false; // هر لینکی که ساختار استاندارد نداشته باشد رد می‌شود
    }

    return false;
  }

  // مسدود کردن آی‌پی‌های محلی، لوپ‌بک و تله‌های شبکه‌ای
  static bool _isValidHost(String host) {
    if (host.isEmpty || host.length < 3) return false;
    final lower = host.toLowerCase();

    if (lower == 'localhost' ||
        lower == '0.0.0.0' ||
        lower.startsWith('127.') ||
        lower.startsWith('192.168.') ||
        lower.startsWith('10.') ||
        lower.startsWith('169.254.')) {
      return false;
    }
    return true;
  }

  // بررسی معتبر بودن پورت شبکه
  static bool _isValidPort(int port) {
    return port > 0 && port <= 65535;
  }
}
