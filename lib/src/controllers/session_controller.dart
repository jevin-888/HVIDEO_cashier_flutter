import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../i18n/app_localization.dart';
import '../models/models.dart';
import '../storage/app_config_store.dart';

class SessionController extends ChangeNotifier {
  SessionController({ApiClient? apiClient, AppConfigStore? configStore})
    : apiClient = apiClient ?? ApiClient(),
      _configStore = configStore ?? AppConfigStore();

  final ApiClient apiClient;
  final AppConfigStore _configStore;

  bool initialized = false;
  bool loading = false;
  String? errorMessage;
  Employee? employee;
  List<String> permissions = const [];
  String shiftName = '白班';
  AppConfig config = const AppConfig();
  AppLanguage language = AppLanguage.chinese;

  bool get isLoggedIn => employee != null;

  bool canAccessModule(String module) =>
      employee != null &&
      (employee!.roleId == 'admin' ||
          employee!.modulePermissions.contains(module));

  Future<void> initialize() async {
    config = await _configStore.load();
    language = AppLanguage.fromCode(config.languageCode);
    apiClient.configure(baseUrl: config.serverBaseUrl);
    initialized = true;
    notifyListeners();
  }

  Future<void> setLanguage(AppLanguage value) async {
    if (language == value) return;
    language = value;
    config = AppConfig(
      serverBaseUrl: config.serverBaseUrl,
      employeeNo: config.employeeNo,
      languageCode: value.code,
    );
    await _configStore.save(config);
    notifyListeners();
  }

  Future<bool> login({
    required String serverBaseUrl,
    required String employeeNo,
    required String password,
    String shiftName = '白班',
  }) async {
    loading = true;
    errorMessage = null;
    notifyListeners();
    try {
      final normalized = ApiClient.normalizeBaseUrl(serverBaseUrl);
      apiClient.configure(baseUrl: normalized);
      final result = await apiClient.login(
        employeeNo: employeeNo.trim(),
        password: password,
      );
      apiClient.setToken(result.token);
      employee = result.employee;
      permissions = result.permissions;
      this.shiftName = shiftName;
      config = AppConfig(
        serverBaseUrl: normalized,
        employeeNo: employeeNo.trim(),
        languageCode: language.code,
      );
      await _configStore.save(config);
      return true;
    } on ApiException catch (error) {
      errorMessage = error.message;
      apiClient.setToken(null);
      return false;
    } catch (error) {
      errorMessage = '登录失败：$error';
      apiClient.setToken(null);
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void logout() {
    employee = null;
    permissions = const [];
    shiftName = '白班';
    errorMessage = null;
    apiClient.setToken(null);
    notifyListeners();
  }

  @override
  void dispose() {
    apiClient.close();
    super.dispose();
  }
}
