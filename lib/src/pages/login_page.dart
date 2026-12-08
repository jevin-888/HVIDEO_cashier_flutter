import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/session_controller.dart';
import '../i18n/app_localization.dart';
import '../services/server_discovery.dart';
import '../services/app_version.dart';
import '../theme/app_theme.dart';
import '../widgets/change_password_dialog.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.session, this.serverDiscovery});

  final SessionController session;
  final ServerDiscovery? serverDiscovery;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  String _shiftName = '白班';
  late final TextEditingController _serverController;
  late final TextEditingController _employeeController;
  late final TextEditingController _passwordController;
  final _formKey = GlobalKey<FormState>();
  bool _obscurePassword = true;
  late final ServerDiscovery _serverDiscovery;
  bool _discovering = false;
  int _discoveryGeneration = 0;
  String? _discoveryMessage;
  bool? _serverConnected;
  String _version = '';

  @override
  void initState() {
    super.initState();
    _serverController = TextEditingController(
      text: widget.session.config.serverBaseUrl,
    );
    _employeeController = TextEditingController(
      text: widget.session.config.employeeNo,
    );
    _passwordController = TextEditingController();
    _serverDiscovery = widget.serverDiscovery ?? ServerDiscovery();
    AppVersion.read().then((value) {
      if (mounted) setState(() => _version = 'v${value.split('+').first}');
    });
    _discoverServers();
  }

  @override
  void dispose() {
    _discoveryGeneration++;
    _serverDiscovery.cancel();
    _serverController.dispose();
    _employeeController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (widget.session.loading) return;
    if (_discovering ||
        _serverConnected != true ||
        _serverController.text.trim().isEmpty) {
      setState(
        () => _discoveryMessage = translate(
          '未连接服务器，请先点击重新连接',
          widget.session.language,
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    _discoveryGeneration++;
    _serverDiscovery.cancel();
    await widget.session.login(
      serverBaseUrl: _serverController.text,
      employeeNo: _employeeController.text,
      password: _passwordController.text,
      shiftName: _shiftName,
    );
  }

  Future<void> _changePassword() async {
    widget.session.apiClient.configure(baseUrl: _serverController.text);
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ChangePasswordDialog(
        api: widget.session.apiClient,
        employeeNo: _employeeController.text,
      ),
    );
    if (mounted && changed == true) {
      _passwordController.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('密码已修改，请使用新密码登录'))));
    }
  }

  Future<void> _discoverServers({bool preferSaved = true}) async {
    final generation = ++_discoveryGeneration;
    setState(() {
      _discovering = true;
      _serverConnected = null;
      _discoveryMessage = translate('正在查找服务器', widget.session.language);
    });
    try {
      final servers = await _serverDiscovery.discover(
        preferredBaseUrl: _serverController.text,
        preferSaved: preferSaved,
      );
      if (!mounted || generation != _discoveryGeneration) return;
      setState(() {
        if (servers.isNotEmpty) {
          _serverController.text = servers.first.baseUrl;
          _discoveryMessage = null;
          _serverConnected = true;
        } else {
          _discoveryMessage = translate(
            _discoveryFailureKey(),
            widget.session.language,
          );
          _serverConnected = false;
        }
      });
    } catch (_) {
      if (!mounted || generation != _discoveryGeneration) return;
      setState(() {
        _discoveryMessage = translate(
          '自动查找失败，请点击重新连接',
          widget.session.language,
        );
        _serverConnected = false;
      });
    } finally {
      if (mounted && generation == _discoveryGeneration) {
        setState(() => _discovering = false);
      }
    }
  }

  String _discoveryFailureKey() {
    switch (_serverDiscovery.lastFailureReason) {
      case 'config':
      case 'invalid_address':
        return '服务器配置文件格式错误，请修正后点击重新连接';
      case 'timeout':
        return '服务器响应超时，请检查服务、端口、防火墙和路由';
      case 'socket':
      case 'transport':
        return '无法连接服务器，请检查网络、端口和监听地址';
      case 'http_status':
        return '服务器已连接，但返回错误状态，请检查服务器版本';
      case 'protocol':
        return '服务器已连接，但接口协议不匹配，请更新服务器';
      case 'network':
        return '无法读取本机网络配置，请点击重新连接';
      default:
        return '未找到服务器，请确认服务已启动且网络可达';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _LoginBackground()),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  color: AppColors.surface.withValues(alpha: 0.96),
                  child: Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Form(
                          key: _formKey,
                          child: AnimatedBuilder(
                            animation: widget.session,
                            builder: (context, _) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Icon(
                                  Icons.point_of_sale_rounded,
                                  size: 52,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  context.tr('HVideo 收银系统'),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  context.tr('员工账号登录'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white60),
                                ),
                                const SizedBox(height: 28),
                                _ServerConnectionStatus(
                                  connected: _serverConnected,
                                  discovering: _discovering,
                                  onReconnect: widget.session.loading
                                      ? null
                                      : () => _discoverServers(
                                          preferSaved: false,
                                        ),
                                ),
                                if (_discoveryMessage != null &&
                                    _serverConnected != true &&
                                    !_discovering) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    _discoveryMessage!,
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 14),
                                DropdownButtonFormField<String>(
                                  key: const ValueKey('shift-selector'),
                                  initialValue: _shiftName,
                                  decoration: InputDecoration(
                                    labelText: context.tr('班次'),
                                    prefixIcon: Icon(Icons.schedule_rounded),
                                  ),
                                  items: [
                                    DropdownMenuItem(
                                      value: '白班',
                                      child: Text(context.tr('白班 12:00-00:00')),
                                    ),
                                    DropdownMenuItem(
                                      value: '夜班',
                                      child: Text(context.tr('夜班 00:00-12:00')),
                                    ),
                                    DropdownMenuItem(
                                      value: '全天班',
                                      child: Text(context.tr('全天班')),
                                    ),
                                  ],
                                  onChanged: widget.session.loading
                                      ? null
                                      : (value) {
                                          if (value != null) {
                                            setState(() => _shiftName = value);
                                          }
                                        },
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _employeeController,
                                  enabled: !widget.session.loading,
                                  autofocus: true,
                                  textInputAction: TextInputAction.next,
                                  decoration: InputDecoration(
                                    labelText: context.tr('登录账号/工号'),
                                    prefixIcon: Icon(Icons.badge_outlined),
                                  ),
                                  validator: (value) =>
                                      value == null || value.trim().isEmpty
                                      ? context.tr('请输入登录账号')
                                      : null,
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _passwordController,
                                  enabled: !widget.session.loading,
                                  obscureText: _obscurePassword,
                                  onFieldSubmitted: (_) => _submit(),
                                  decoration: InputDecoration(
                                    labelText: context.tr('密码'),
                                    prefixIcon: const Icon(Icons.lock_outline),
                                    suffixIcon: IconButton(
                                      onPressed: () => setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      ),
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                      ),
                                    ),
                                  ),
                                  validator: (value) =>
                                      value == null || value.isEmpty
                                      ? context.tr('请输入密码')
                                      : null,
                                ),
                                if (widget.session.errorMessage != null) ...[
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppColors.danger.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: AppColors.danger.withValues(
                                          alpha: 0.55,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      context.trMessage(
                                        widget.session.errorMessage!,
                                      ),
                                      style: const TextStyle(
                                        color: Color(0xFFFF9A9D),
                                      ),
                                    ),
                                  ),
                                ],
                                TextButton(
                                  onPressed:
                                      _serverConnected == true &&
                                          !widget.session.loading
                                      ? _changePassword
                                      : null,
                                  child: Text(context.tr('修改密码')),
                                ),
                                const SizedBox(height: 20),
                                FilledButton.icon(
                                  onPressed:
                                      widget.session.loading ||
                                          _discovering ||
                                          _serverConnected != true
                                      ? null
                                      : _submit,
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 15,
                                    ),
                                    backgroundColor: AppColors.primary,
                                  ),
                                  icon: widget.session.loading
                                      ? const SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.login_rounded),
                                  label: Text(
                                    widget.session.loading
                                        ? context.tr('正在登录...')
                                        : context.tr('登录'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 25,
                        left: 20,
                        child: Text(
                          _version,
                          key: const ValueKey('software-version'),
                          style: const TextStyle(
                            color: Color(0xFFBCCCDC),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const LanguageMenu(),
                            IconButton(
                              key: const ValueKey('close-application'),
                              tooltip: context.tr('退出软件'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => const MethodChannel(
                                'hvideo_cashier/window',
                              ).invokeMethod<void>('close'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginBackground extends StatelessWidget {
  const _LoginBackground();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.4, -0.6),
          radius: 1.25,
          colors: [Color(0xFF173C58), AppColors.background],
        ),
      ),
    );
  }
}

class _ServerConnectionStatus extends StatelessWidget {
  const _ServerConnectionStatus({
    required this.connected,
    required this.discovering,
    required this.onReconnect,
  });

  final bool? connected;
  final bool discovering;
  final VoidCallback? onReconnect;

  @override
  Widget build(BuildContext context) {
    final isConnected = connected == true;
    final color = discovering
        ? AppColors.warning
        : isConnected
        ? AppColors.success
        : AppColors.danger;
    final label = discovering
        ? context.tr('正在连接服务器')
        : isConnected
        ? context.tr('已连接服务器')
        : context.tr('未连接服务器');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            discovering
                ? Icons.sync_rounded
                : isConnected
                ? Icons.cloud_done_rounded
                : Icons.cloud_off_rounded,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w800),
            ),
          ),
          if (!discovering && !isConnected)
            TextButton.icon(
              onPressed: onReconnect,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(context.tr('重新连接')),
              style: TextButton.styleFrom(foregroundColor: color),
            ),
        ],
      ),
    );
  }
}
