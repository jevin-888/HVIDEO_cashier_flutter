import 'dart:convert';
import 'dart:io';

class AppConfig {
  const AppConfig({
    this.serverBaseUrl = '',
    this.employeeNo = 'admin',
    this.languageCode = 'zh',
  });

  final String serverBaseUrl;
  final String employeeNo;
  final String languageCode;

  Map<String, dynamic> toJson() => {
    'serverBaseUrl': serverBaseUrl,
    'employeeNo': employeeNo,
    'languageCode': languageCode,
  };

  factory AppConfig.fromJson(Map<String, dynamic> json) => AppConfig(
    serverBaseUrl: '${json['serverBaseUrl'] ?? ''}',
    employeeNo: '${json['employeeNo'] ?? 'admin'}',
    languageCode: '${json['languageCode'] ?? 'zh'}',
  );
}

class AppConfigStore {
  File get _file {
    final appData = Platform.environment['APPDATA'];
    final root = appData == null || appData.isEmpty
        ? Directory.current.path
        : appData;
    return File(
      '$root${Platform.pathSeparator}HVideo Cashier${Platform.pathSeparator}settings.json',
    );
  }

  Future<AppConfig> load() async {
    try {
      if (!await _file.exists()) return const AppConfig();
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is! Map) return const AppConfig();
      return AppConfig.fromJson(
        decoded.map((key, value) => MapEntry('$key', value)),
      );
    } catch (_) {
      return const AppConfig();
    }
  }

  Future<void> save(AppConfig config) async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(config.toJson()),
      flush: true,
    );
  }
}
