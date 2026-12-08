import 'package:flutter/services.dart';

class AppVersion {
  static Future<String> read() async {
    try {
      return await const MethodChannel(
            'hvideo_cashier/window',
          ).invokeMethod<String>('version') ??
          'unknown';
    } on PlatformException {
      return 'unknown';
    } on MissingPluginException {
      return 'unknown';
    }
  }
}
