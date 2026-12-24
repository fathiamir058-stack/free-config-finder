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
  String? _connectedConfigRaw;

  List<TestedConfig> _allStableConfigs = [];
  List<WarpConfigResult> _warpConfigs = [];
  List<String> _customSources = [];
  String _selectedProtocol = 'ALL';
  bool _isWorking = false;
  double _progress = 0.0;
  String _statusText = 'آماده اسکن با هسته واقعی V2Ray و اتصال مستقیم';
  String _securityReport = '';

  @override
  void initState() {
    super.initState();
    _v2ray = FlutterV2ray(
      onStatusChanged: (status) {
        if (mounted) setState(() => _vpnStatus = status);
      },
    );
    _v2ray.initializeV2Ray();
    _loadSavedData();
  }

  Future<void> _toggleConnect(TestedConfig item) async {
    if (_vpnStatus.state == 'CONNECTED' && _connectedConfigRaw == item.rawConfig) {
      await _v2ray.stopV2Ray();
      setState(() {
        _connectedConfigRaw = null;
        _statusText = 'اتصال قطع شد.';
      });
      return;
    }
    try {
      final hasPermission = await _v2ray.requestPermission();
      if (!hasPermission) {
        _showSnack('مجوز VPN داده نشد!');
        return;
      }
      if (_vpnStatus.state == 'CONNECTED') await _v2ray.stopV2Ray();
      final parser = FlutterV2ray.parseFromURL(item.rawConfig);
      await _v2ray.startV2Ray(
        remark: item.remark,
        config: parser.getFullConfiguration(),
        proxyOnly: false,
      );
      setState(() {
        _connectedConfigRaw = item.rawConfig;
        _statusText = 'متصل شد به: ${item.remark}';
      });
    } catch (_) {
      _showSnack('خطا در اتصال به این سرور!');
    }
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
        if (loadedWarp.isNotEmpty || loadedPublic.isNotEmpty) {
          _statusText =
              'بازیابی از حافظه: ${loadedWarp.length} اختصاصی | ${loadedPublic.length} عمومی';
        }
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

  List<TestedConfig> get _filteredConfigs {
    if (_selectedProtocol == 'ALL') return _allStableConfigs;
    return _allStableConfigs
        .where((c) => c.protocol == _selectedProtocol)
        .toList();
  }
  Future<void> _generateDedicatedWarp() async {
    setState(() {
      _isWorking = true;
      _progress = 0.0;
      _warpConfigs = [];
      _securityReport = '';
      _statusText = 'در حال ساخت کانفیگ ضد‌فیلتر Hiddify و WireGuard...';
    });
    final results = await WarpGenerator.generateDedicatedWarpConfigs(
      onStatus: (msg) {
        if (mounted) setState(() => _statusText = msg);
      },
    );
    setState(() {
      _warpConfigs = results;
      _isWorking = false;
      _progress = 1.0;
      _statusText = '${results.length} کانفیگ WARP و Hiddify ضد‌فیلتر ساخته شد!';
    });
    if (results.isNotEmpty) await _saveData();
  }

  Future<void> _startScanAndTest() async {
    if (_vpnStatus.state == 'CONNECTED') {
      await _v2ray.stopV2Ray();
      _connectedConfigRaw = null;
    }
    setState(() {
      _isWorking = true;
      _progress = 0.0;
      _allStableConfigs = [];
      _securityReport = '';
      _statusText = 'مرحله ۱: جمع‌آوری از استخر ۱۰۰ منبع...';
    });
    final rawConfigs = await ConfigCollector.fetchAllConfigs(
      customSources: _customSources,
    );
    if (rawConfigs.isEmpty) {
      setState(() {
        _isWorking = false;
        _statusText = 'کانفیگی پیدا نشد! وضعیت اینترنت را بررسی کنید.';
      });
      return;
    }
    setState(() {
      _securityReport =
          '${ConfigCollector.activeSourcesUsed} منبع | ${rawConfigs.length} سالم | ${ConfigCollector.blockedBySecurity} مسدود';
      _statusText = 'مرحله ۲: تست واقعی عبور ترافیک با هسته Xray...';
    });
    final tested = await ConfigTester.testConfigs(
      rawConfigs,
      onProgress: (checked, total, stable) {
        if (mounted) {
          setState(() {
            _progress = checked / total;
            _statusText = 'تست واقعی Xray: $checked از $total | فعال واقعی: $stable';
          });
        }
      },
    );
    setState(() {
      _allStableConfigs = tested;
      _isWorking = false;
      _progress = 1.0;
      _statusText = tested.isEmpty
          ? 'سرور فعالی روی این اینترنت پاسخ نداد.'
          : '${tested.length} سرور ۱۰۰٪ واقعی و تست‌شده آماده است!';
    });
    if (tested.isNotEmpty) await _saveData();
  }

  void _openCustomSourcesDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text('منابع دلخواه شما',
              textDirection: TextDirection.rtl, style: TextStyle(fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  decoration: const InputDecoration(
                    hintText: 'لینک سابسکریپشن را وارد کنید...',
                    hintStyle: TextStyle(fontSize: 12),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final url = controller.text.trim();
                      if (url.startsWith('http') && !_customSources.contains(url)) {
                        setState(() => _customSources.add(url));
                        setDialogState(() {});
                        controller.clear();
                        await _saveData();
                      }
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('افزودن منبع'),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
                  ),
                ),
                const SizedBox(height: 8),
                if (_customSources.isEmpty)
                  const Text('منبعی ثبت نشده است.',
                      style: TextStyle(color: Colors.white54, fontSize: 12))
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 150),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _customSources.length,
                      itemBuilder: (c, i) => ListTile(
                        dense: true,
                        title: Text(_customSources[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11)),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.redAccent, size: 18),
                          onPressed: () async {
                            setState(() => _customSources.removeAt(i));
                            setDialogState(() {});
                            await _saveData();
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('بستن', style: TextStyle(color: Colors.tealAccent)),
            ),
          ],
        ),
      ),
    );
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
    final visibleList = _filteredConfigs;
    final isConnected = _vpnStatus.state == 'CONNECTED';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Config Finder v7.0'),
        backgroundColor: const Color(0xFF1E1E1E),
        actions: [
          IconButton(
            icon: const Icon(Icons.playlist_add, color: Colors.cyanAccent),
            onPressed: _openCustomSourcesDialog,
          ),
          if (_warpConfigs.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.vpn_key, color: Colors.purpleAccent),
              onPressed: () => _copyToClipboard(
                _warpConfigs.map((e) => e.warpUri).join('\n'),
                'تمام کانفیگ‌های WARP کپی شد!',
              ),
            ),
          if (visibleList.isNotEmpty) ...[
            TextButton.icon(
              onPressed: () => _copyToClipboard(
                visibleList.take(5).map((e) => e.rawConfig).join('\n'),
                '۵ سرور برتر کپی شد!',
              ),
              icon: const Icon(Icons.bolt, color: Colors.amberAccent, size: 18),
              label: const Text('۵ برتر', style: TextStyle(color: Colors.amberAccent)),
            ),
            IconButton(
              icon: const Icon(Icons.copy_all, color: Colors.greenAccent),
              onPressed: () => _copyToClipboard(
                visibleList.map((e) => e.rawConfig).join('\n'),
                'تمام ${visibleList.length} سرور کپی شد!',
              ),
            ),
          ]
        ],
      ),
      body: Column(
        children: [
          if (isConnected)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
              color: Colors.green.shade900,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () async {
                      await _v2ray.stopV2Ray();
                      setState(() {
                        _connectedConfigRaw = null;
                        _statusText = 'اتصال VPN قطع شد.';
                      });
                    },
                    child: const Text('قطع اتصال', style: TextStyle(color: Colors.white)),
                  ),
                  Text(
                    'متصل به VPN | ↓ ${_vpnStatus.downloadSpeed} ↑ ${_vpnStatus.uploadSpeed}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.all(12),
            color: const Color(0xFF1A1A1A),
            child: Column(
              children: [
                Text(_statusText,
                    style: const TextStyle(fontSize: 13, color: Colors.white),
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center),
                if (_securityReport.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(_securityReport,
                      style: const TextStyle(fontSize: 11.5, color: Colors.tealAccent),
                      textDirection: TextDirection.rtl),
                ],
                if (_isWorking) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    backgroundColor: Colors.white12,
                    color: Colors.tealAccent,
                  ),
                ],
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 42,
                  child: ElevatedButton.icon(
                    onPressed: _isWorking ? null : _generateDedicatedWarp,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('ساخت کانفیگ اختصاصی WARP و Hiddify',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.deepPurple, foregroundColor: Colors.white),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 42,
                  child: ElevatedButton.icon(
                    onPressed: _isWorking ? null : _startScanAndTest,
                    icon: const Icon(Icons.security),
                    label: const Text('شکار و تست واقعی با هسته Xray داخل برنامه',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal, foregroundColor: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          if (_warpConfigs.isNotEmpty)
            Container(
              color: const Color(0xFF201A2B),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                    child: Text('کانفیگ‌های WARP و Hiddify ضد‌فیلتر:',
                        style: TextStyle(
                            color: Colors.purpleAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 12),
                        textDirection: TextDirection.rtl),
                  ),
                  ..._warpConfigs.map((w) => Card(
                        color: const Color(0xFF2A213A),
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                        child: ListTile(
                          dense: true,
                          leading: Chip(
                            label: Text('${w.pingMs} ms',
                                style: const TextStyle(fontSize: 11, color: Colors.white)),
                            backgroundColor: Colors.deepPurple,
                          ),
                          title: Text('${w.warpUri.startsWith("warp://") ? "Hiddify Noise" : "WireGuard"} • ${w.cleanIp}:${w.port}',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                          trailing: IconButton(
                            icon: const Icon(Icons.copy, color: Colors.purpleAccent),
                            onPressed: () =>
                                _copyToClipboard(w.warpUri, 'کانفیگ کپی شد!'),
                          ),
                        ),
                      )),
                ],
              ),
            ),
          if (_allStableConfigs.isNotEmpty)
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              color: const Color(0xFF161616),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: ['ALL', 'VLESS', 'TROJAN', 'VMESS', 'SS'].map((proto) {
                  final count = proto == 'ALL'
                      ? _allStableConfigs.length
                      : _allStableConfigs.where((c) => c.protocol == proto).length;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text('$proto ($count)', style: const TextStyle(fontSize: 12)),
                      selected: _selectedProtocol == proto,
                      selectedColor: Colors.teal,
                      onSelected: (_) => setState(() => _selectedProtocol = proto),
                    ),
                  );
                }).toList(),
              ),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: visibleList.length,
              itemBuilder: (context, index) {
                final item = visibleList[index];
                final isThisConnected =
                    isConnected && _connectedConfigRaw == item.rawConfig;
                final pingColor = item.avgPingMs < 600
                    ? Colors.greenAccent
                    : (item.avgPingMs < 1300 ? Colors.amberAccent : Colors.orangeAccent);

                return Card(
                  color: isThisConnected ? const Color(0xFF1B3B2B) : const Color(0xFF1E1E1E),
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: ListTile(
                    leading: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: pingColor.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pingColor.withOpacity(0.5)),
                      ),
                      child: Text('${item.avgPingMs} ms',
                          style: TextStyle(
                              color: pingColor, fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                    title: Text(item.remark,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text('${item.protocol} • تست واقعی Xray',
                        style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            isThisConnected ? Icons.stop_circle : Icons.play_circle_fill,
                            color: isThisConnected ? Colors.redAccent : Colors.greenAccent,
                            size: 28,
                          ),
                          onPressed: () => _toggleConnect(item),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy, color: Colors.white70),
                          onPressed: () =>
                              _copyToClipboard(item.rawConfig, 'کانفیگ "${item.remark}" کپی شد!'),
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
