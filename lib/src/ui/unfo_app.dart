import 'package:flutter/material.dart';

import '../state/scan_controller.dart';
import '../theme.dart';
import 'home_page.dart';
import 'stamp.dart';

class UnfoApp extends StatefulWidget {
  const UnfoApp({super.key});

  @override
  State<UnfoApp> createState() => _UnfoAppState();
}

class _UnfoAppState extends State<UnfoApp> {
  final ScanController _controller = ScanController();
  var _warmed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_warmed) return;
    _warmed = true;
    for (final asset in kStampSheet) {
      precacheImage(AssetImage(asset), context);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Unfo',
      debugShowCheckedModeBanner: false,
      theme: buildUnfoTheme(),
      home: HomePage(controller: _controller),
    );
  }
}
