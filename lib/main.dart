import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'collector.dart';
import 'tester.dart';
import 'warp_generator.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF121212),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final FlutterV2ray _v2ray;
  V2RayStatus _vpnStatus = V2RayStatus();

  List<TestedConfig> _allStableConfigs = [];
  List<WarpConfigResult> _warpConfigs = [];
  List<String> _customSources = [];

  bool _autoConnectDesired = false;
  bool _isScanningNow = false;
  int _currentServerIndex = 0;
  Timer? _watchdogTimer;

  double _progress = 0.0;
  String _statusText = 'آماده اسکن سریع و اتصال هوشمند';
  String _securityReport = '';

  @override
  void initState() {
    super.initState();
    _v2ray = FlutterV2ray(
      onStatusChanged: (status) {
        if (mounted) setState(() => _vpnStatus = status);
      },
    );
    _initEngine();
  }

  Future<void> _initEngine() async {
    await _v2ray.initializeV2Ray();
    await _loadSavedData();
    _startWatchdog();
  }

  @override
  void dispose() {
    _watchdogTimer?.cancel();
    super.dispose();
  }

  void _startWatchdog() {
    _watchdogTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!mounted || !_autoConnectDesired) return;
      if (_allStableConfigs.isEmpty) return;

      if (_vpnStatus.state != 'CONNECTED') {
        await _connectToIndex(_currentServerIndex);
        return;
      }

      try {
        final currentCfg =
            _allStableConfigs[_currentServerIndex % _allStableConfigs.length];
        final parser = FlutterV2ray.parseFromURL(currentCfg.rawConfig);
        final delay = await _v2ray
            .getServerDelay(
              config: parser.getFullConfiguration(),
              url: 'http://cp.cloudflare.com/generate_204',
            )
            .timeout(const Duration(milliseconds: 4500), onTimeout: () => -1);

        if (delay <= 0 || delay > 2500) {
          _currentServerIndex =
              (_currentServerIndex + 1) % _allStableConfigs.length;
          if (mounted) {
            setState(() {
              _statusText =
                  'تعویض خودکار به سرور #${_currentServerIndex + 1}...';
            });
          }
          await _connectToIndex(_currentServerIndex);
        }
      } catch (_) {}
    });
  }

  Future<void> _connectToIndex(int index) async {
    if (_allStableConfigs.isEmpty) return;
    final target = _allStableConfigs[index % _allStableConfigs.length];

    try {
      final hasPermission = await _v2ray.requestPermission();
      if (!hasPermission) {
        setState(() => _autoConnectDesired = false);
        _showSnack('مجوز VPN داده نشد!');
        return;
      }

      if (_vpnStatus.state == 'CONNECTED') {
        await _v2ray.stopV2Ray();
      }

      final parser = FlutterV2ray.parseFromURL(target.rawConfig);
      await _v2ray.startV2Ray(
        remark: target.remark,
        config: parser.getFullConfiguration(),
        proxyOnly: false,
      );

      if (mounted) {
        setState(() {
          _statusText =
              'متصل به سرور #${(index % _allStableConfigs.length) + 1}: ${target.remark}';
        });
      }
    } catch (_) {
      _currentServerIndex = (index + 1) % _allStableConfigs.length;
    }
  }

  Future<void> _toggleSmartConnect() async {
    if (_autoConnectDesired) {
      setState(() {
        _autoConnectDesired = false;
        _statusText = 'اتصال خودکار متوقف شد.';
      });
      if (_vpnStatus.state == 'CONNECTED') {
        await _v2ray.stopV2Ray();
      }
      return;
    }

    setState(() {
      _autoConnectDesired = true;
      _statusText = 'در حال یافتن سریع‌ترین سرور و اتصال...';
    });

    if (_allStableConfigs.isNotEmpty) {
      _currentServerIndex = 0;
      await _connectToIndex(0);
    }

    if (!_isScanningNow) {
      await _runFastScan();
    }
  }
  Future<void> _runFastScan() async {
    if (_isScanningNow) return;
    if (_vpnStatus.state == 'CONNECTED' && !_autoConnectDesired) {
      await _v2ray.stopV2Ray();
    }

    setState(() {
      _isScanningNow = true;
      _progress = 0.0;
      _statusText = 'دریافت لیست سرورها از منابع...';
    });

    final rawConfigs = await ConfigCollector.fetchAllConfigs(
      customSources: _customSources,
    );

    if (rawConfigs.isEmpty) {
      if (mounted) {
        setState(() {
          _isScanningNow = false;
          _statusText = 'کانفیگی دریافت نشد؛ وضعیت اینترنت را بررسی کنید.';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _securityReport =
            '${ConfigCollector.activeSourcesUsed} منبع | ${rawConfigs.length} سالم';
        _statusText = 'تست موازی ۶تایی Xray در حال اجراست...';
      });
    }

    final tested = await ConfigTester.testConfigs(
      rawConfigs,
      v2rayEngine: _v2ray,
      onProgress: (checked, total, stable) {
        if (mounted) {
          setState(() {
            _progress = checked / total;
            _statusText = 'بررسی $checked از $total | سالم: $stable';
          });
        }
      },
      onServerFound: (foundItem) async {
        if (!mounted) return;
        final wasEmpty = _allStableConfigs.isEmpty;
        setState(() {
          _allStableConfigs.add(foundItem);
          _allStableConfigs.sort((a, b) => a.avgPingMs.compareTo(b.avgPingMs));
        });
        // به محض پیدا شدن اولین سرور سالم، اگر دکمه اتصال هوشمند روشن بود، فوری وصل شو!
        if (wasEmpty && _autoConnectDesired && _vpnStatus.state != 'CONNECTED') {
          _currentServerIndex = 0;
          await _connectToIndex(0);
        }
      },
    );

    if (!mounted) return;
    setState(() {
      _isScanningNow = false;
      _progress = 1.0;
      _statusText = _allStableConfigs.isEmpty
          ? 'سرور فعالی روی این نت یافت نشد؛ دوباره اسکن کنید.'
          : 'اسکن کامل شد: ${_allStableConfigs.length} سرور تاییدشده آماده است!';
    });

    if (_allStableConfigs.isNotEmpty) {
      await _saveData();
    }
  }

  Future<void> _generateDedicatedWarp() async {
    setState(() {
      _isScanningNow = true;
      _warpConfigs = [];
      _statusText = 'ساخت کانفیگ اختصاصی WARP...';
    });

    final results = await WarpGenerator.generateDedicatedWarpConfigs(
      onStatus: (msg) {
        if (mounted) setState(() => _statusText = msg);
      },
    );

    if (!mounted) return;
    setState(() {
      _warpConfigs = results;
      _isScanningNow = false;
      _statusText = '${results.length} کانفیگ WARP ساخته شد!';
    });

    if (results.isNotEmpty) await _saveData();
  }

  Future<void> _loadSavedData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedCustom = prefs.getStringList('custom_sources') ?? [];
      final savedWarpJson = prefs.getStringList('saved_warp') ?? [];
      final savedPublicJson = prefs.getStringList('saved_public') ?? [];

      final loadedWarp = <WarpConfigResult>[];
      for (final item in savedWarpJson) {
        final d = jsonDecode(item);
        loadedWarp.add(WarpConfigResult(
          warpUri: d['uri'] ?? '',
          cleanIp: d['ip'] ?? '',
          port: d['port'] ?? 2408,
          pingMs: d['ping'] ?? 0,
        ));
      }

      final loadedPublic = <TestedConfig>[];
      for (final item in savedPublicJson) {
        final d = jsonDecode(item);
        loadedPublic.add(TestedConfig(
          rawConfig: d['raw'] ?? '',
          protocol: d['proto'] ?? 'VLESS',
          remark: d['remark'] ?? 'Server',
          avgPingMs: d['ping'] ?? 0,
          jitterMs: d['jitter'] ?? 0,
          tlsVerified: d['tls'] ?? true,
        ));
      }

      if (!mounted) return;
      setState(() {
        _customSources = savedCustom;
        _warpConfigs = loadedWarp;
        _allStableConfigs = loadedPublic;
      });
    } catch (_) {}
  }

  Future<void> _saveData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('custom_sources', _customSources);
      await prefs.setStringList(
        'saved_warp',
        _warpConfigs
            .map((w) => jsonEncode({
                  'uri': w.warpUri,
                  'ip': w.cleanIp,
                  'port': w.port,
                  'ping': w.pingMs,
                }))
            .toList(),
      );
      await prefs.setStringList(
        'saved_public',
        _allStableConfigs
            .map((c) => jsonEncode({
                  'raw': c.rawConfig,
                  'proto': c.protocol,
                  'remark': c.remark,
                  'ping': c.avgPingMs,
                  'jitter': c.jitterMs,
                  'tls': c.tlsVerified,
                }))
            .toList(),
      );
    } catch (_) {}
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, textDirection: TextDirection.rtl),
        duration: const Duration(seconds: 2),
        backgroundColor: Colors.teal,
      ),
    );
  }

  void _copyToClipboard(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    _showSnack(message);
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = _vpnStatus.state == 'CONNECTED';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Config Finder v8.5 Fast'),
        backgroundColor: const Color(0xFF1E1E1E),
        actions: [
          if (_allStableConfigs.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.delete_sweep, color: Colors.orangeAccent),
              tooltip: 'پاک کردن لیست قبلی',
              onPressed: () {
                setState(() => _allStableConfigs.clear());
              },
            ),
            IconButton(
              icon: const Icon(Icons.copy_all, color: Colors.greenAccent),
              onPressed: () => _copyToClipboard(
                _allStableConfigs.map((e) => e.rawConfig).join('\n'),
                'تمام ${_allStableConfigs.length} سرور کپی شد!',
              ),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            color: const Color(0xFF1A1A1A),
            child: Column(
              children: [
                Text(
                  _statusText,
                  style: const TextStyle(fontSize: 13.5, color: Colors.white),
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                ),
                if (isConnected) ...[
                  const SizedBox(height: 6),
                  Text(
                    'متصل به اینترنت  |  ↓ ${_vpnStatus.downloadSpeed}  ↑ ${_vpnStatus.uploadSpeed}',
                    style: const TextStyle(
                        color: Colors.greenAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 12),
                  ),
                ],
                if (_securityReport.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    _securityReport,
                    style: const TextStyle(
                        fontSize: 11.5, color: Colors.tealAccent),
                    textDirection: TextDirection.rtl,
                  ),
                ],
                if (_isScanningNow) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    backgroundColor: Colors.white12,
                    color: Colors.tealAccent,
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _toggleSmartConnect,
                    icon: Icon(
                        _autoConnectDesired
                            ? Icons.stop_circle
                            : Icons.power_settings_new,
                        size: 24),
                    label: Text(
                      _autoConnectDesired
                          ? 'قطع اتصال هوشمند'
                          : 'اتصال هوشمند خودکار (سریع)',
                      style: const TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _autoConnectDesired
                          ? Colors.redAccent
                          : Colors.green.shade700,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isScanningNow ? null : _runFastScan,
                        icon: const Icon(Icons.radar, size: 18),
                        label: const Text('اسکن سریع سرورها',
                            style: TextStyle(fontSize: 12.5)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed:
                            _isScanningNow ? null : _generateDedicatedWarp,
                        icon: const Icon(Icons.auto_awesome, size: 18),
                        label: const Text('ساخت WARP اختصاصی',
                            style: TextStyle(fontSize: 12.5)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.deepPurple,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_warpConfigs.isNotEmpty)
            Container(
              color: const Color(0xFF201A2B),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: _warpConfigs
                    .take(3)
                    .map((w) => ListTile(
                          dense: true,
                          leading: Chip(
                            label: Text('${w.pingMs} ms',
                                style: const TextStyle(fontSize: 11)),
                            backgroundColor: Colors.deepPurple,
                          ),
                          title: Text(
                              '${w.warpUri.startsWith("wireguard://") ? "WireGuard Key" : "Hiddify WARP"} • ${w.cleanIp}:${w.port}',
                              style: const TextStyle(fontSize: 12)),
                          trailing: IconButton(
                            icon: const Icon(Icons.copy,
                                color: Colors.purpleAccent, size: 18),
                            onPressed: () => _copyToClipboard(
                                w.warpUri, 'کانفیگ WARP کپی شد!'),
                          ),
                        ))
                    .toList(),
              ),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: _allStableConfigs.length,
              itemBuilder: (context, index) {
                final item = _allStableConfigs[index];
                final isActive = _autoConnectDesired &&
                    (_currentServerIndex % _allStableConfigs.length) == index;
                return Card(
                  color: isActive
                      ? const Color(0xFF1B3B2B)
                      : const Color(0xFF1E1E1E),
                  margin:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: ListTile(
                    leading: Chip(
                      label: Text('${item.avgPingMs} ms',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.greenAccent)),
                      backgroundColor: Colors.black45,
                    ),
                    title: Text(item.remark,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.bold)),
                    subtitle: Text('${item.protocol} • رتبه #${index + 1}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.white54)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.play_arrow,
                              color: Colors.greenAccent, size: 22),
                          onPressed: () {
                            setState(() {
                              _autoConnectDesired = true;
                              _currentServerIndex = index;
                            });
                            _connectToIndex(index);
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy,
                              color: Colors.white70, size: 20),
                          onPressed: () => _copyToClipboard(
                              item.rawConfig, 'کانفیگ کپی شد!'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
