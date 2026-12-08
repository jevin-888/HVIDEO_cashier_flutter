import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/storage/app_config_store.dart';
import 'package:hvideo_cashier/src/controllers/session_controller.dart';
import 'package:hvideo_cashier/src/i18n/app_localization.dart';
import 'package:hvideo_cashier/src/pages/login_page.dart';
import 'package:hvideo_cashier/src/services/server_discovery.dart';

class _Discovery extends ServerDiscovery {
  var result = Completer<List<DiscoveredServer>>();
  String? failure;

  @override
  String? get lastFailureReason => failure;

  @override
  Future<List<DiscoveredServer>> discover({
    required String preferredBaseUrl,
    bool preferSaved = true,
  }) => result.future;
}

const _server = DiscoveredServer(
  baseUrl: 'http://192.168.2.11:9898/api/v1',
  machineCode: 'server-a',
);

Future<void> _showLogin(
  WidgetTester tester,
  _Discovery discovery, {
  SessionController? suppliedSession,
}) async {
  final session = suppliedSession ?? SessionController();
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: AnimatedBuilder(
        animation: session,
        builder: (context, _) => AppLanguageScope(
          language: session.language,
          onChanged: session.setLanguage,
          child: LoginPage(session: session, serverDiscovery: discovery),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('超时显示响应超时且不硬编码端口，重连成功清除提示', (tester) async {
    final discovery = _Discovery()..failure = 'timeout';
    await _showLogin(tester, discovery);
    discovery.result.complete([]);
    await tester.pumpAndSettle();
    const message = '服务器响应超时，请检查服务、端口、防火墙和路由';
    expect(find.text(message), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    for (final language in AppLanguage.values.skip(1)) {
      expect(translate(message, language), isNot(message));
    }
    discovery.result = Completer<List<DiscoveredServer>>();
    await tester.tap(find.text('重新连接'));
    discovery.failure = null;
    discovery.result.complete([_server]);
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);
    expect(find.text('已连接服务器'), findsOneWidget);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hvideo_cashier/window'),
          (call) async => call.method == 'version' ? '1.0.1+2' : null,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hvideo_cashier/window'),
          null,
        );
  });
  testWidgets('版本号在登录框左上角且取自原生构建版本', (tester) async {
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    discovery.result.complete([]);
    await tester.pumpAndSettle();
    final version = find.byKey(const ValueKey('software-version'));
    expect(tester.widget<Text>(version).data, 'v1.0.1');
    final card = tester.getRect(find.byType(Card));
    final label = tester.getRect(version);
    expect(card.contains(label.topLeft), isTrue);
    expect(label.left - card.left, lessThan(30));
    expect(label.top - card.top, lessThan(40));
    expect(
      label.right,
      lessThan(tester.getRect(find.byType(LanguageMenu)).left),
    );
  });
  testWidgets('发现期间和失败后按钮与回车均不登录，重连后只用发现地址', (tester) async {
    final requests = <Uri>[];
    final session = SessionController(
      apiClient: ApiClient(
        httpClient: MockClient((request) async {
          requests.add(request.url);
          return http.Response('{"code":401,"message":"test rejected"}', 401);
        }),
      ),
    )..config = const AppConfig(serverBaseUrl: 'http://127.0.0.1:9898/api/v1');
    final discovery = _Discovery();
    await _showLogin(tester, discovery, suppliedSession: session);
    final login = find.byType(FilledButton);
    expect(tester.widget<FilledButton>(login).onPressed, isNull);
    await tester.enterText(find.byType(TextFormField).at(1), '1234');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(requests, isEmpty);
    discovery.result.complete([]);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(login).onPressed, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(requests, isEmpty);

    discovery.result = Completer<List<DiscoveredServer>>();
    await tester.tap(find.text('重新连接'));
    await tester.pump();
    expect(tester.widget<FilledButton>(login).onPressed, isNull);
    discovery.result.complete([_server]);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(login).onPressed, isNotNull);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(requests.map((uri) => uri.toString()), [
      '${_server.baseUrl}/auth/employee/login',
    ]);
  });

  testWidgets('进入登录页自动查找并填入唯一服务器', (tester) async {
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    expect(find.text('正在连接服务器'), findsOneWidget);
    discovery.result.complete([_server]);
    await tester.pumpAndSettle();
    expect(find.text(_server.baseUrl), findsNothing);
    expect(find.text('服务器已就绪'), findsNothing);
    expect(find.text('已连接服务器'), findsOneWidget);
  });

  testWidgets('地址不会显示在登录界面，迟到的发现结果仍更新状态', (tester) async {
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    discovery.result.complete([_server]);
    await tester.pumpAndSettle();
    expect(find.text('服务器已就绪'), findsNothing);
    expect(find.text(_server.baseUrl), findsNothing);
  });

  testWidgets('发现多服务器时自动选择且不显示地址', (tester) async {
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    discovery.result.complete([
      _server,
      const DiscoveredServer(
        baseUrl: 'http://192.168.2.12:9898/api/v1',
        machineCode: 'server-b',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('发现 2 台服务器，已自动选择可用服务器'), findsNothing);
    expect(find.text(_server.baseUrl), findsNothing);
  });

  testWidgets('退出页面后丢弃结果', (tester) async {
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    await tester.pumpWidget(const SizedBox());
    discovery.result.complete([_server]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('找不到服务器显示未连接状态', (tester) async {
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    discovery.result.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('未连接服务器'), findsOneWidget);
    expect(find.text('未找到服务器，请确认服务已启动且网络可达'), findsOneWidget);
    expect(find.text('重新连接'), findsOneWidget);
    await tester.tap(find.text('重新连接'));
    await tester.pump();
    expect(find.text('未连接服务器'), findsOneWidget);
  });

  testWidgets('语言按钮位于登录卡片右上角并可打开五语菜单', (tester) async {
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    discovery.result.complete(const []);
    await tester.pumpAndSettle();
    final card = find.byType(Card);
    final menu = find.byType(LanguageMenu);
    expect(find.descendant(of: card, matching: menu), findsOneWidget);
    final cardRect = tester.getRect(card);
    final menuRect = tester.getRect(menu);
    expect(cardRect.contains(menuRect.topLeft), isTrue);
    expect(cardRect.contains(menuRect.bottomRight), isTrue);
    expect(menuRect.top - cardRect.top, lessThan(24));
    expect(cardRect.right - menuRect.right, lessThan(72));
    await tester.tap(find.byIcon(Icons.language_rounded));
    await tester.pumpAndSettle();
    expect(find.text('中文'), findsOneWidget);
    expect(find.text('Bahasa Indonesia'), findsOneWidget);
    expect(find.text('Tiếng Việt'), findsOneWidget);
    expect(find.text('ไทย'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(translate('员工账号登录', AppLanguage.english), 'Employee login');
    for (final language in AppLanguage.values.skip(1)) {
      expect(translate('登录', language), isNot('登录'));
    }
  });

  testWidgets('登录卡片关闭按钮发送应用退出请求', (tester) async {
    const channel = MethodChannel('hvideo_cashier/window');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'version') return '1.0.1+2';
      calls.add(call);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final discovery = _Discovery();
    await _showLogin(tester, discovery);
    discovery.result.complete([_server]);
    await tester.pumpAndSettle();
    final close = find.byKey(const ValueKey('close-application'));
    final cardRect = tester.getRect(find.byType(Card));
    final closeRect = tester.getRect(close);
    expect(cardRect.contains(closeRect.topLeft), isTrue);
    expect(cardRect.contains(closeRect.bottomRight), isTrue);
    expect(cardRect.right - closeRect.right, lessThan(24));
    expect(closeRect.top - cardRect.top, lessThan(24));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(calls.single.method, 'close');
    expect(calls.single.arguments, isNull);
  });
}
