import 'package:flutter/material.dart';
import 'dart:ui';

import 'src/app.dart';
import 'src/services/diagnostic_log.dart';
import 'src/services/app_version.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DiagnosticLog.instance.write('app.start', {
    'version': await AppVersion.read(),
  });
  FlutterError.onError = (details) {
    DiagnosticLog.instance.write('app.flutter_error', {
      'errorType': details.exception.runtimeType.toString(),
      'stack': details.stack?.toString(),
    });
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    DiagnosticLog.instance.write('app.unhandled_error', {
      'errorType': error.runtimeType.toString(),
      'stack': stack.toString(),
    });
    return true;
  };
  runApp(const HVideoCashierApp());
}
