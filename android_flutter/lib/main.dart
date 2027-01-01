import 'package:flutter/material.dart';

import 'core/archive.dart';
import 'pages/home_page.dart';

void main() {
  runApp(const PageStraightenApp());
}

class PageStraightenApp extends StatelessWidget {
  const PageStraightenApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '竹子扫描',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F7CF6)),
        useMaterial3: true,
      ),
      home: const RootPage(),
    );
  }
}

class RootPage extends StatefulWidget {
  const RootPage({super.key});

  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> {
  final store = ArchiveStore();
  bool ready = false;

  @override
  void initState() {
    super.initState();
    store.init().then((_) {
      if (mounted) setState(() { ready = true; });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Color(0xFF2F7CF6))),
      );
    }
    return HomePage(store: store);
  }
}
