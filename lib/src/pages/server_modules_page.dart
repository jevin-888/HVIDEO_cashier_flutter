import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_windows/webview_windows.dart';

import '../controllers/session_controller.dart';
import '../i18n/app_localization.dart';
import '../models/cashier_action.dart';
import '../theme/app_theme.dart';

class ServerModulesPage extends StatefulWidget {
  const ServerModulesPage({
    super.key,
    required this.session,
    required this.module,
    this.language = AppLanguage.chinese,
    this.cashierAction,
    this.onCashierReturn,
  });

  final SessionController session;
  final String? module;
  final AppLanguage language;
  final CashierActionRequest? cashierAction;
  final VoidCallback? onCashierReturn;

  @override
  State<ServerModulesPage> createState() => _ServerModulesPageState();
}

class _ServerModulesPageState extends State<ServerModulesPage> {
  static Future<void>? _environment;
  static bool _environmentReady = false;
  WebviewController? _webview;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Timer? _timeout;
  Timer? _probeTimer;
  bool _connecting = false;
  int _navigationEpoch = 0;
  bool _connected = false;
  bool _busy = true;
  String? _error;
  late final Uri _pageUri;
  int _generation = 0;
  int? _sentActionId;

  static Future<void> _initializeEnvironment() async {
    final root =
        Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    final profile = Directory(
      '$root${Platform.pathSeparator}HVideo Cashier'
      '${Platform.pathSeparator}WebView2',
    );
    await profile.create(recursive: true);
    await WebviewController.initializeEnvironment(userDataPath: profile.path);
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_forwardOpenShortcut);
    final api = Uri.parse(widget.session.apiClient.baseUrl);
    _pageUri = api.replace(
      path:
          '${api.path.substring(0, api.path.length - '/api/v1'.length)}/static/cashier/index.html',
      queryParameters: {'desktop': '1', 'v': '20260925-checkout-snapshot'},
      fragment: '',
    );
    unawaited(_initialize());
  }

  bool _forwardOpenShortcut(KeyEvent event) {
    if (widget.cashierAction?.action != CashierAction.open ||
        _busy ||
        !_connected ||
        _error != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed) {
      return false;
    }
    final key = event.logicalKey == LogicalKeyboardKey.f5
        ? 'F5'
        : event.logicalKey == LogicalKeyboardKey.escape
        ? 'Escape'
        : null;
    if (key == null) return false;
    if (event is KeyDownEvent) unawaited(_sendOpenShortcut(key));
    return true;
  }

  Future<void> _sendOpenShortcut(String key) async {
    try {
      await _webview?.executeScript(
        _guardedScript(
          '(document.activeElement || document.body).dispatchEvent('
          'new KeyboardEvent("keydown", {key: ${jsonEncode(key)}, bubbles: true, cancelable: true}))',
        ),
      );
    } catch (_) {
      if (mounted) _fail('业务页面加载失败，请重新加载');
    }
  }

  Future<void> _initialize() async {
    final generation = ++_generation;
    _startTimeout();
    try {
      try {
        if (!_environmentReady) {
          await (_environment ??= _initializeEnvironment());
          _environmentReady = true;
          _environment = null;
        }
      } catch (_) {
        _environment = null;
        rethrow;
      }
      if (!mounted || generation != _generation) return;
      final controller = WebviewController();
      await controller.initialize();
      if (!mounted || generation != _generation) {
        await controller.dispose();
        return;
      }
      _webview = controller;
      await controller.setBackgroundColor(const Color(0xFF0D1628));
      await controller.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      _subscriptions.add(controller.webMessage.listen(_onMessage));
      _subscriptions.add(
        controller.onLoadError.listen((_) {
          _fail('模块页面加载失败，请确认服务器在线后重试');
        }),
      );
      _subscriptions.add(
        controller.url.listen((url) {
          if (url != 'about:blank' && !_isModuleUrl(url)) {
            unawaited(controller.stop());
            _connected = false;
            _fail('页面已离开收银模块，请重新加载');
          }
        }),
      );
      _subscriptions.add(
        controller.loadingState.listen((state) {
          if (state == LoadingState.loading && mounted) {
            _navigationEpoch++;
            _connected = false;
            setState(() => _busy = true);
            _startTimeout();
          } else if (state == LoadingState.navigationCompleted) {
            unawaited(_tryConnect());
          }
        }),
      );
      if (!mounted || generation != _generation) return;
      setState(() {});
      await _load();
    } catch (_) {
      _fail('无法启动内嵌页面，请确认已安装 Microsoft Edge WebView2 Runtime 后重试');
    }
  }

  bool _isModuleUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.hasAuthority &&
        uri.origin == _pageUri.origin &&
        uri.path == _pageUri.path &&
        uri.queryParameters['desktop'] == '1';
  }

  void _startTimeout() {
    _timeout?.cancel();
    _probeTimer?.cancel();
    // WebView's one-shot ready message can be missed on a cold start. Verify
    // readiness in the trusted document as well, without reloading the page.
    _probeTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      unawaited(_tryConnect());
    });
    _timeout = Timer(const Duration(seconds: 25), () {
      _fail('模块页面未完成加载，请确认服务器连接后重试');
    });
  }

  void _fail(String message) {
    message = translate(message, widget.language);
    _timeout?.cancel();
    _probeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
    unawaited(_recordLoadFailure(message));
  }

  Future<void> _recordLoadFailure(String message) async {
    try {
      // Record document readiness only, never the session token or form data.
      final snapshot = await _webview
          ?.executeScript('''
        JSON.stringify({readyState: document.readyState,
          page: location.origin + location.pathname,
          desktop: window.hvideoDesktop === true,
          bridge: typeof window.hvideoDesktopConnect,
          modules: typeof window.showPage})
      ''')
          .timeout(const Duration(seconds: 2));
      final root =
          Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
      final directory = Directory(
        '$root${Platform.pathSeparator}HVideo Cashier${Platform.pathSeparator}logs',
      );
      await directory.create(recursive: true);
      await File(
        '${directory.path}${Platform.pathSeparator}module-loading.log',
      ).writeAsString(
        '${DateTime.now().toIso8601String()} $message $snapshot\n',
        mode: FileMode.append,
      );
    } catch (_) {
      // Diagnostics must not prevent retry or logout.
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    _sentActionId = null;
    _navigationEpoch++;
    setState(() {
      _connected = false;
      _busy = true;
      _error = null;
    });
    _startTimeout();
    if (_webview == null) {
      await _initialize();
    } else {
      try {
        final freshUri = _pageUri.replace(
          queryParameters: {
            ..._pageUri.queryParameters,
            'load': '${DateTime.now().microsecondsSinceEpoch}',
          },
        );
        await _webview!.loadUrl(freshUri.toString());
      } catch (_) {
        _fail('模块页面加载失败，请重试');
      }
    }
  }

  // Check the document again inside JS so a navigation cannot receive a token.
  String _guardedScript(String expression) =>
      '''
    (() => {
      if (location.origin !== ${jsonEncode(_pageUri.origin)} ||
          location.pathname !== ${jsonEncode(_pageUri.path)} ||
          new URLSearchParams(location.search).get('desktop') !== '1') return false;
      return $expression;
    })()
  ''';

  Future<void> _onMessage(dynamic message) async {
    if (!mounted || message is! Map || message['version'] != 1) return;
    if (_connected &&
        message['id'] == widget.cashierAction?.id &&
        widget.cashierAction != null) {
      if (message['type'] == 'cashierReturn') {
        widget.onCashierReturn?.call();
        return;
      }
      if (message['type'] == 'cashierActionReady') {
        _timeout?.cancel();
        _probeTimer?.cancel();
        setState(() => _busy = false);
        return;
      }
      if (message['type'] == 'cashierActionError') {
        _fail('${message['message'] ?? '业务页面加载失败，请重新加载'}');
        return;
      }
    }
    if (message['type'] == 'sessionExpired' && _connected) {
      widget.session.logout();
      return;
    }
    if (message['type'] != 'ready') return;
    await _tryConnect();
  }

  Future<void> _tryConnect() async {
    if (!mounted ||
        _connected ||
        _connecting ||
        _error != null ||
        _webview == null ||
        !_webview!.value.isInitialized) {
      return;
    }
    final employee = widget.session.employee;
    final token = widget.session.apiClient.sessionToken;
    if (employee == null || token == null) return;
    final epoch = _navigationEpoch;
    final requestedModule = widget.module;
    _connecting = true;
    try {
      final result = await _webview!
          .executeScript(
            _guardedScript(
              'document.readyState !== "loading" && '
              'typeof window.hvideoDesktopConnect === "function" && '
              'typeof window.showPage === "function" && '
              'window.hvideoDesktopConnect(${jsonEncode({
                'token': token,
                'employee': {'id': employee.id, 'employeeNo': employee.employeeNo, 'name': employee.name, 'roleId': employee.roleId, 'extraPermissions': employee.modulePermissions},
                'shiftName': widget.session.shiftName,
                'language': widget.language.code,
                'module': requestedModule,
              })})',
            ),
          )
          .timeout(const Duration(seconds: 3));
      if (!mounted || epoch != _navigationEpoch || result != true) return;
      _timeout?.cancel();
      _probeTimer?.cancel();
      setState(() {
        _connected = true;
        _busy = false;
        _error = null;
      });
      if (widget.module != requestedModule) await _showModule();
      await _showCashierAction();
    } catch (_) {
      // Navigation can invalidate an in-flight script. The bounded readiness
      // probe retries against the next document; it never suppresses timeout.
    } finally {
      _connecting = false;
    }
  }

  Future<void> _showCashierAction() async {
    final request = widget.cashierAction;
    if (!_connected ||
        _webview == null ||
        request == null ||
        request.id == _sentActionId) {
      return;
    }
    _sentActionId = request.id;
    setState(() {
      _busy = true;
      _error = null;
    });
    _startTimeout();
    try {
      final accepted = await _webview!.executeScript(
        _guardedScript(
          'typeof window.hvideoDesktopCashierAction === "function" && '
          'window.hvideoDesktopCashierAction(${jsonEncode(request.toJson())})',
        ),
      );
      if (mounted &&
          widget.cashierAction?.id == request.id &&
          accepted != true) {
        _fail('业务页面不可用，请确认服务器已更新后重试');
      }
    } catch (_) {
      if (mounted && widget.cashierAction?.id == request.id) {
        _fail('业务页面加载失败，请重新加载');
      }
    }
  }

  Future<void> _showModule() async {
    if (!_connected || _webview == null || widget.module == null) return;
    try {
      await _webview!.executeScript(
        _guardedScript(
          'window.hvideoDesktopShowModule(${jsonEncode(widget.module)})',
        ),
      );
    } catch (_) {
      _fail('模块切换失败，请重新加载');
    }
  }

  @override
  void didUpdateWidget(covariant ServerModulesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cashierAction != widget.cashierAction) {
      if (widget.cashierAction != null) {
        unawaited(_showCashierAction());
      } else {
        _timeout?.cancel();
        _probeTimer?.cancel();
        _busy = false;
        _error = null;
        unawaited(
          _webview?.executeScript(
            _guardedScript('window.hvideoDesktopCancelAction?.()'),
          ),
        );
      }
    }
    if (oldWidget.module != widget.module) unawaited(_showModule());
    if (oldWidget.language != widget.language && _connected) {
      unawaited(_setWebLanguage());
    }
  }

  Future<void> _setWebLanguage() async {
    try {
      await _webview?.executeScript(
        _guardedScript(
          'window.hvideoSetLanguage?.(${jsonEncode(widget.language.code)})',
        ),
      );
    } catch (_) {
      // A language change should never interrupt the active module.
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_forwardOpenShortcut);
    _generation++;
    _timeout?.cancel();
    _probeTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_webview?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_webview != null && _webview!.value.isInitialized)
          Webview(
            _webview!,
            permissionRequested: (_, _, _) => WebviewPermissionDecision.deny,
          ),
        if (_busy || _error != null)
          ColoredBox(
            color: const Color(0xFF0D1628),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_busy) const CircularProgressIndicator(),
                  if (_error != null)
                    const Icon(
                      Icons.cloud_off,
                      size: 40,
                      color: AppColors.warning,
                    ),
                  const SizedBox(height: 18),
                  Text(
                    _error ?? context.tr('正在加载模块…'),
                    textAlign: TextAlign.center,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: Text(context.tr('重新加载')),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}
