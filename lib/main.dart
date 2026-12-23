import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'collector.dart';
import 'tester.dart';

void main() {
  runApp(const MyApp());
}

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
  List<TestedConfig> _allStableConfigs = [];
  String _selectedProtocol = 'ALL';
  bool _isWorking = false;
  double _progress = 0.0;
  String _statusText = 'آماده شکار، اسکن امنیتی و تست پایداری ۳ مرحله‌ای';
  String _securityReport = '';

  List<TestedConfig> get _filteredConfigs {
    if (_selectedProtocol == 'ALL') return _allStableConfigs;
    return _allStableConfigs
        .where((c) => c.protocol == _selectedProtocol)
        .toList();
  }

  Future<void> _startScanAndTest() async {
    setState(() {
      _isWorking = true;
      _progress = 0.0;
      _allStableConfigs = [];
      _securityReport = '';
      _statusText = 'مرحله ۱: جستجو در ۲۵+ منبع و اسکن امنیتی...';
    });

    final rawConfigs = await ConfigCollector.fetchAllConfigs();

    if (rawConfigs.isEmpty) {
      setState(() {
        _isWorking = false;
        _statusText = 'کانفیگی پیدا نشد! وضعیت اینترنت را بررسی کنید.';
      });
      return;
    }

    setState(() {
      _securityReport =
          'اسکن امنیتی: ${rawConfigs.length} سالم  |  ${ConfigCollector.blockedBySecurity} مشکوک/خراب مسدود شد';
      _statusText = 'مرحله ۲: تست پایداری ۳ مرحله‌ای روی اینترنت شما...';
    });

    final tested = await ConfigTester.testConfigs(
      rawConfigs,
      onProgress: (checked, total, stable) {
        if (!mounted) return;
        setState(() {
          _progress = checked / total;
          _statusText = 'بررسی شده: $checked از $total  |  سرورهای پایدار: $stable';
        });
      },
    );

    setState(() {
      _allStableConfigs = tested;
      _isWorking = false;
      _progress = 1.0;
      _statusText = tested.isEmpty
          ? 'سروری با پایداری بالا روی این اینترنت پاسخ نداد.'
          : '${tested.length} سرور فوق‌العاده پایدار آماده استفاده است!';
    });
  }

  void _copyToClipboard(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, textDirection: TextDirection.rtl),
        duration: const Duration(seconds: 2),
        backgroundColor: Colors.teal,
      ),
    );
  }

  Color _getPingColor(int ping) {
    if (ping < 300) return Colors.greenAccent;
    if (ping < 650) return Colors.amberAccent;
    return Colors.orangeAccent;
  }

  @override
  Widget build(BuildContext context) {
    final visibleList = _filteredConfigs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Config Finder v4.0 Pro'),
        backgroundColor: const Color(0xFF1E1E1E),
        actions: [
          if (visibleList.isNotEmpty) ...[
            TextButton.icon(
              onPressed: () {
                final top5 = visibleList.take(5).map((e) => e.rawConfig).join('\n');
                _copyToClipboard(top5, '۵ سرور برتر و پایدارتر کپی شد!');
              },
              icon: const Icon(Icons.bolt, color: Colors.amberAccent, size: 18),
              label: const Text('کپی ۵ برتر', style: TextStyle(color: Colors.amberAccent)),
            ),
            IconButton(
              icon: const Icon(Icons.copy_all, color: Colors.greenAccent),
              tooltip: 'کپی کل لیست فعلی',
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
          // پنل کنترل و گزارش امنیت
          Container(
            padding: const EdgeInsets.all(14),
            color: const Color(0xFF1A1A1A),
            child: Column(
              children: [
                Text(
                  _statusText,
                  style: const TextStyle(fontSize: 14, color: Colors.white),
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                ),
                if (_securityReport.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.verified_user, color: Colors.tealAccent, size: 15),
                      const SizedBox(width: 5),
                      Text(
                        _securityReport,
                        style: const TextStyle(fontSize: 12, color: Colors.tealAccent),
                        textDirection: TextDirection.rtl,
                      ),
                    ],
                  ),
                ],
                if (_isWorking) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    backgroundColor: Colors.white12,
                    color: Colors.tealAccent,
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _isWorking ? null : _startScanAndTest,
                    icon: const Icon(Icons.security),
                    label: Text(
                      _isWorking ? 'در حال اسکن امنیتی و تست پایداری...' : 'شروع شکار و اسکن پایداری',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // نوار فیلتر پروتکل‌ها
          if (_allStableConfigs.isNotEmpty)
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              color: const Color(0xFF161616),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: ['ALL', 'VLESS', 'TROJAN', 'VMESS', 'SS'].map((proto) {
                  final isSelected = _selectedProtocol == proto;
                  final count = proto == 'ALL'
                      ? _allStableConfigs.length
                      : _allStableConfigs.where((c) => c.protocol == proto).length;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text('$proto ($count)', style: const TextStyle(fontSize: 12)),
                      selected: isSelected,
                      selectedColor: Colors.teal,
                      onSelected: (_) {
                        setState(() {
                          _selectedProtocol = proto;
                        });
                      },
                    ),
                  );
                }).toList(),
              ),
            ),

          // لیست سرورهای پایدار
          Expanded(
            child: ListView.builder(
              itemCount: visibleList.length,
              itemBuilder: (context, index) {
                final item = visibleList[index];
                final pingColor = _getPingColor(item.avgPingMs);

                return Card(
                  color: const Color(0xFF1E1E1E),
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: ListTile(
                    leading: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: pingColor.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pingColor.withOpacity(0.5)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${item.avgPingMs} ms',
                            style: TextStyle(
                              color: pingColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            '±${item.jitterMs}',
                            style: const TextStyle(color: Colors.white54, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                    title: Text(
                      item.remark,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text(
                      '${item.protocol}  •  رتبه #${index + 1}  •  نوسان ${item.jitterMs}ms',
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.copy, color: Colors.white70),
                      onPressed: () => _copyToClipboard(
                        item.rawConfig,
                        'کانفیگ "${item.remark}" کپی شد!',
                      ),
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
