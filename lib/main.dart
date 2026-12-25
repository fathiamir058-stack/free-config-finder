import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'collector.dart';
import 'tester.dart';
import 'config_optimizer.dart';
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
  bool _busy = false;
  int _failCount = 0;
  String? _activeRaw;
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
    _watchdogTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      if (!mounted || !_autoConnectDesired) return;
      if (_busy || _isScanningNow || _activeRaw == null) return;
      _busy = true;
      try {
        if (await _isAlive()) {
          _failCount = 0;
        } else if (++_failCount >= 2 && _autoConnectDesired) {
          _failCount = 0;
          setState(() {
            _allStableConfigs.removeWhere((c) => c.rawConfig == _activeRaw);
            _statusText = 'سرور قطع شد؛ در حال تعویض...';
          });
          await _disconnect();
          final ok = await _connectBest();
          if (!ok && _autoConnectDesired) await _scanAndConnect();
        }
      } finally {
        _busy = false;
      }
    });
  }

  Future<bool> _isAlive() async {
    try {
      final ms = await _v2ray
          .getConnectedServerDelay(url: 'http://cp.cloudflare.com/generate_204')
          .timeout(const Duration(seconds: 5), onTimeout: () => -1);
      return ms > 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> _disconnect() async {
    _activeRaw = null;
    try {
      await _v2ray.stopV2Ray();
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 600));
  }
  Future<bool> _connectTo(TestedConfig target) async {
    try {
      if (!await _v2ray.requestPermission()) {
        if (mounted) {
          setState(() => _autoConnectDesired = false);
          _showSnack('مجوز VPN داده نشد!');
        }
        return false;
      }
      if (_activeRaw != null) await _disconnect();
      if (mounted) {
        setState(() => _statusText = 'در حال اتصال به ${target.remark}...');
      }
      final cfgJson = target.optimizedConfigJson.isNotEmpty
          ? target.optimizedConfigJson
          : ConfigOptimizer.optimizeConfig(target.rawConfig);
      await _v2ray.startV2Ray(
        remark: target.remark,
        config: cfgJson,
        proxyOnly: false,
      );
      _activeRaw = target.rawConfig;
      for (int i = 0; i < 8; i++) {
        if (!_autoConnectDesired) {
          await _disconnect();
          return false;
        }
        await Future.delayed(const Duration(milliseconds: 500));
        if (_vpnStatus.state.toUpperCase() == 'CONNECTED' && i >= 3) break;
      }

      bool ok = await _isAlive();
      if (!ok && _autoConnectDesired) {
        await Future.delayed(const Duration(milliseconds: 1200));
        ok = await _isAlive();
      }
      if (!_autoConnectDesired || (!ok && _vpnStatus.state.toUpperCase() != 'CONNECTED')) {
        await _disconnect();
        return false;
      }
      _failCount = 0;
      if (mounted) {
        setState(() => _statusText = 'متصل شد: ${target.remark}');
      }
      return true;
    } catch (_) {
      await _disconnect();
      return false;
    }
  }

  Future<bool> _connectBest() async {
    for (final item in List<TestedConfig>.from(_allStableConfigs)) {
      if (!mounted || !_autoConnectDesired) return false;
      if (await _connectTo(item)) return true;
    }
    return false;
  }

  Future<void> _toggleSmartConnect() async {
    if (_autoConnectDesired) {
      setState(() {
        _autoConnectDesired = false;
        _statusText = 'اتصال خودکار متوقف شد.';
      });
      await _disconnect();
      return;
    }

    if (_busy) {
      setState(() => _autoConnectDesired = true);
      return;
    }

    setState(() {
      _autoConnectDesired = true;
      _statusText = 'در حال اتصال...';
    });

    _busy = true;
    try {
      if (!await _connectBest() && _autoConnectDesired) {
        await _scanAndConnect();
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _scanAndConnect() async {
    await _runFastScan();
    if (mounted && _autoConnectDesired && !await _connectBest()) {
      if (mounted && _autoConnectDesired) {
        setState(() {
          _autoConnectDesired = false;
          _statusText = 'سرور سالمی پیدا نشد؛ دوباره تلاش کنید.';
        });
      }
    }
  }

  Future<void> _onScanPressed() async {
    if (_busy) return;
    _busy = true;
    try {
      await _scanAndConnect();
    } finally {
      _busy = false;
    }
  }
  Future<void> _runFastScan() async {
    if (_isScanningNow) return;

    setState(() {
      _isScanningNow = true;
      _progress = 0.0;
      _statusText = 'دریافت لیست سرورها از منابع...';
    });

    try {
      await _disconnect();

      final rawConfigs = await ConfigCollector.fetchAllConfigs(
        customSources: _customSources,
      );

      if (rawConfigs.isEmpty) {
        if (mounted) {
          setState(() => _statusText =
              'کانفیگی دریافت نشد؛ وضعیت اینترنت را بررسی کنید.');
        }
        return;
      }

      if (!mounted) return;
      setState(() {
        _allStableConfigs.clear();
        _securityReport =
            '${ConfigCollector.activeSourcesUsed} منبع | ${rawConfigs.length} کانفیگ';
        _statusText = 'تست سرورها در حال اجراست...';
      });

      await ConfigTester.testConfigs(
        rawConfigs,
        v2rayEngine: _v2ray,
        onProgress: (checked, total, stable) {
          if (mounted) {
            setState(() {
              _progress = total == 0 ? 0 : checked / total;
              _statusText = 'بررسی $checked از $total | سالم: $stable';
            });
          }
        },
        onServerFound: (foundItem) {
          if (!mounted) return;
          setState(() {
            _allStableConfigs.add(foundItem);
            _allStableConfigs
                .sort((a, b) => a.avgPingMs.compareTo(b.avgPingMs));
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _statusText = _allStableConfigs.isEmpty
            ? 'سرور فعالی روی این نت یافت نشد؛ دوباره اسکن کنید.'
            : '${_allStableConfigs.length} سرور تاییدشده آماده است.';
      });
      if (_allStableConfigs.isNotEmpty) await _saveData();
    } catch (_) {
      if (mounted) setState(() => _statusText = 'خطا در اسکن؛ دوباره تلاش کنید.');
    } finally {
      if (mounted) setState(() => _isScanningNow = false);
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
        title: const Text('جاویدان'),
        backgroundColor: const Color(0xFF1E1E1E),
        actions: [
          if (_allStableConfigs.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.delete_sweep, color: Colors.orangeAccent),
              tooltip: 'پاک کردن لیست قبلی',
              onPressed: () {
                setState(() => _allStableConfigs.clear());
                _saveData();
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
                        onPressed: _isScanningNow ? null : _onScanPressed,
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
                final isActive = item.rawConfig == _activeRaw;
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
                    subtitle: Text(item.speedKbps > 0 ? '${item.protocol} • ${item.speedKbps} KB/s • #${index + 1}' : '${item.protocol} • رتبه #${index + 1}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.white54)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.play_arrow,
                              color: Colors.greenAccent, size: 22),
                          onPressed: () async {
                            if (_busy || _isScanningNow) return;
                            _busy = true;
                            setState(() => _autoConnectDesired = true);
                            final ok = await _connectTo(item);
                            _busy = false;
                            if (!ok && mounted) {
                              setState(() {
                                _autoConnectDesired = false;
                                _statusText = 'این سرور پاسخ نداد.';
                              });
                            }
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
