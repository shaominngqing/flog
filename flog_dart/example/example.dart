import 'package:flog_dart/flog_dart.dart';
import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Flog.init();
  debugPrint('flog ready');

  runApp(const MaterialApp(
    home: Scaffold(
      body: Center(child: Text('Open flog and look for “flog ready” in Logs.')),
    ),
  ));
}
