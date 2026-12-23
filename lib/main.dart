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
  List<TestedConfig> _workingConfigs = [];
  bool _isWorking = false;
  double _progress = 0.0;
  String _statusText = 'برای شکار و تست سرعت سرورها دکمه زیر را بزنید';

  Future<void> _startScanAndTest() async {
    setState(() {
      _isWorking = true;
      _progress = 0.0;
      _workingConfigs = [];
      _statusText = 'مرحله ۱: در حال جمع‌آوری کانفیگ‌ها از منابع...';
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
      _statusText =
          '${rawConfigs.length} کانفیگ پیدا شد. در حال تست پینگ روی اینترنت شما...';
    });

    final tested = await ConfigTester.testConfigs(
      rawConfigs,
      onProgress: (checked, total, working) {
        if (!mounted) return;
        setState(() {
          _progress = checked / total;
          _statusText =
              'تست شده: $checked از $total  |  سرورهای سالم: $working';
        });
      },
    );

    setState(() {
      _workingConfigs = tested;
      _isWorking = false;
      _progress = 1.0;
      _statusText = tested.isEmpty
          ? 'هیچ سرور سالمی روی اینترنت فعلی پاسخ نداد.'
          : '${tested.length} سرور سالم و سریع آماده استفاده است!';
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
    if (ping < 700) return Colors.amberAccent;
    return Colors.orangeAccent;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Config Finder v3.0'),
        backgroundColor: const Color(0xFF1E1E1E),
        actions: [
          if (_workingConfigs.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.copy_all, color: Colors.greenAccent),
              tooltip: 'کپی کل سرورهای سالم',
              onPressed: () => _copyToClipboard(
                _workingConfigs.map((e) => e.rawConfig).join('\n'),
                'تمام ${_workingConfigs.length} سرور سالم در کلیپ‌بورد کپی شد!',
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // پنل وضعیت و دکمه اسکن
          Container(
            padding: const EdgeInsets.all(16),
            color: const Color(0xFF1A1A1A),
            child: Column(
              children: [
                Text(
                  _statusText,
                  style: const TextStyle(fontSize: 14, color: Colors.white),
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                ),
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
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isWorking ? null : _startScanAndTest,
                    icon: const Icon(Icons.speed),
                    label: Text(
                      _isWorking ? 'در حال اسکن و تست پینگ...' : 'شروع شکار و تست سرعت',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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

          // لیست سرورهای سالم و مرتب‌شده بر اساس سرعت
          Expanded(
            child: ListView.builder(
              itemCount: _workingConfigs.length,
              itemBuilder: (context, index) {
                final item = _workingConfigs[index];
                final pingColor = _getPingColor(item.pingMs);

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
                      child: Text(
                        '${item.pingMs} ms',
                        style: TextStyle(
                          color: pingColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    title: Text(
                      item.remark,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text(
                      '${item.protocol}  •  رتبه #${index + 1}',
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
