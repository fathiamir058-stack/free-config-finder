import 'package:flutter/material.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          title: const Text('Config Finder v1.0'),
          backgroundColor: const Color(0xFF1E1E1E),
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Text(
            'کارخانه ساخت اپلیکیشن با موفقیت راه‌اندازی شد!',
            style: TextStyle(color: Colors.greenAccent, fontSize: 18),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
