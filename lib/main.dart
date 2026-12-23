import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'collector.dart';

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
  List<String> _configs = [];
  bool _isLoading = false;
  String _statusText = 'برای دریافت جدیدترین کانفیگ‌ها دکمه زیر را بزنید';

  Future<void> _startCollecting() async {
    setState(() {
      _isLoading = true;
      _statusText = 'در حال جستجو در منابع اینترنتی...';
      _configs = [];
    });

    final results = await ConfigCollector.fetchAllConfigs();

    setState(() {
      _configs = results;
      _isLoading = false;
      _statusText = results.isEmpty
          ? 'کانفیگی پیدا نشد! وضعیت اینترنت را بررسی کنید.'
          : '${results.length} کانفیگ یکتا شکار شد!';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Config Finder v2.0'),
        backgroundColor: const Color(0xFF1E1E1E),
        actions: [
          if (_configs.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.copy_all, color: Colors.greenAccent),
              tooltip: 'کپی کل لیست',
              onPressed: () => _copyToClipboard(
                _configs.join('\n'),
                'تمام ${_configs.length} کانفیگ در کلیپ‌بورد کپی شد!',
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // بخش کنترل و دکمه جستجو
          Container(
            padding: const EdgeInsets.all(16),
            color: const Color(0xFF1A1A1A),
            child: Column(
              children: [
                Text(
                  _statusText,
                  style: const TextStyle(fontSize: 15, color: Colors.white70),
                  textDirection: TextDirection.rtl,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isLoading ? null : _startCollecting,
                    icon: _isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.radar),
                    label: Text(
                      _isLoading ? 'در حال جستجو...' : 'شروع جستجو و جمع‌آوری',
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

          // بخش نمایش لیست کانفیگ‌ها
          Expanded(
            child: ListView.builder(
              itemCount: _configs.length,
              itemBuilder: (context, index) {
                final config = _configs[index];
                final protocol = config.split('://').first.toUpperCase();
                return Card(
                  color: const Color(0xFF1E1E1E),
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.teal.withOpacity(0.2),
                      child: Text(
                        protocol.substring(0, 2),
                        style: const TextStyle(color: Colors.tealAccent, fontSize: 12),
                      ),
                    ),
                    title: Text(
                      '$protocol  #${index + 1}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      config,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.copy, color: Colors.white70),
                      onPressed: () => _copyToClipboard(
                        config,
                        'کانفیگ شماره ${index + 1} کپی شد!',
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
