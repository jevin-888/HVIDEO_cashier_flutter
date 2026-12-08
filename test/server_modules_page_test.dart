import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/controllers/session_controller.dart';
import 'package:hvideo_cashier/src/models/models.dart';
import 'package:hvideo_cashier/src/pages/server_modules_page.dart';
import 'package:hvideo_cashier/src/pages/cashier_page.dart';
import 'package:hvideo_cashier/src/models/cashier_action.dart';
import 'package:hvideo_cashier/src/widgets/room_card.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const plugin = MethodChannel('io.jns.webview.win');
  const controller = MethodChannel('io.jns.webview.win/1');
  const events = MethodChannel('io.jns.webview.win/1/events');
  late SessionController session;
  late List<String> scripts;
  late List<String> urls;
  bool ready = false;
  int roomReads = 0;

  Future<void> emit(String type, dynamic value) async {
    binding.defaultBinaryMessenger.handlePlatformMessage(
      events.name,
      const StandardMethodCodec().encodeSuccessEnvelope({
        'type': type,
        'value': value,
      }),
      (_) {},
    );
  }

  setUp(() {
    scripts = [];
    urls = [];
    ready = false;
    roomReads = 0;
    session = SessionController(
      apiClient: ApiClient(
        httpClient: MockClient((request) async {
          dynamic data = [];
          if (request.url.path.endsWith('/rooms')) {
            roomReads++;
            data = [
              {'id': 'room-1', 'name': 'A', 'status': 0},
              {'id': 'room-2', 'name': 'VIP888', 'status': 0},
            ];
          }
          return http.Response(
            jsonEncode({'code': 0, 'data': data}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
    );
    session.employee = const Employee(
      id: 'test',
      employeeNo: '1001',
      name: '测试',
      roleId: 'cashier',
      modulePermissions: ['cashier'],
    );
    session.apiClient.configure(
      baseUrl: 'http://cashier.test/api/v1',
      token: 'test-token',
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(plugin, (
      call,
    ) async {
      if (call.method == 'initialize') return {'textureId': 1};
      return null;
    });
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      events,
      (_) async => null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(controller, (
      call,
    ) async {
      if (call.method == 'loadUrl') urls.add(call.arguments as String);
      if (call.method == 'executeScript') {
        scripts.add(call.arguments as String);
        return jsonEncode(ready);
      }
      return null;
    });
  });

  tearDown(() {
    session.dispose();
    for (final channel in [plugin, controller, events]) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    }
  });

  Future<void> show(WidgetTester tester, String? module) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ServerModulesPage(session: session, module: module),
      ),
    );
    // Environment setup includes an actual directory existence check.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  testWidgets('丢失就绪通知时主动探测恢复，菜单切换复用页面', (tester) async {
    await show(tester, null);
    expect(urls, hasLength(1));
    expect(find.text('正在加载模块…'), findsOneWidget);
    ready = true;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('正在加载模块…'), findsNothing);
    expect(scripts.single, contains('"module":null'));
    expect(
      scripts.single,
      contains('location.origin !== "http://cashier.test"'),
    );
    for (final module in [
      'member',
      'reservation',
      'warehouse',
      'finance',
      'base-settings',
      'system',
    ]) {
      await show(tester, module);
      expect(find.text('正在加载模块…'), findsNothing);
    }
    expect(urls, hasLength(1));
    await close(tester);
  });

  testWidgets('导航完成主动握手，重复就绪不会重复初始化', (tester) async {
    await show(tester, 'system');
    ready = true;
    await emit('loadingStateChanged', 2);
    await tester.pump();
    await tester.pump();
    expect(find.text('正在加载模块…'), findsNothing);
    final count = scripts.length;
    await emit(
      'webMessageReceived',
      jsonEncode({'type': 'ready', 'version': 1}),
    );
    await tester.pump();
    expect(scripts, hasLength(count));
    await close(tester);
  });

  testWidgets('未就绪有超时提示，重试后可恢复', (tester) async {
    await show(tester, 'member');
    await tester.pump(const Duration(seconds: 26));
    await tester.pump();
    expect(find.text('模块页面未完成加载，请确认服务器连接后重试'), findsOneWidget);
    ready = true;
    await tester.tap(find.text('重新加载'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(urls, hasLength(2));
    expect(find.text('正在加载模块…'), findsNothing);
    expect(find.text('重新加载'), findsNothing);
    await close(tester);
  });

  testWidgets('仅收银权限也能点击四个业务按钮和结账台，携带当前房间并在返回后刷新', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ready = true;
    await tester.pumpWidget(MaterialApp(home: CashierPage(session: session)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.byType(RoomCard).at(1));
    await tester.pump();
    for (final entry in {
      '开房': CashierAction.open,
      '打印': CashierAction.print,
      '点单': CashierAction.order,
      '结账': CashierAction.checkout,
      '结账台': CashierAction.desk,
      '更多房间操作': CashierAction.room,
      'F1': CashierAction.open,
      'F2': CashierAction.print,
      'F3': CashierAction.order,
      'F4': CashierAction.checkout,
    }.entries) {
      final readsBefore = roomReads;
      final key = {
        'F1': LogicalKeyboardKey.f1,
        'F2': LogicalKeyboardKey.f2,
        'F3': LogicalKeyboardKey.f3,
        'F4': LogicalKeyboardKey.f4,
      }[entry.key];
      if (key == null) {
        await tester.tap(find.text(entry.key));
      } else {
        await tester.sendKeyEvent(key);
      }
      await tester.pump();
      final request = tester
          .widget<ServerModulesPage>(find.byType(ServerModulesPage))
          .cashierAction!;
      expect(request.action, entry.value);
      expect(request.roomId, 'room-2');
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      expect(
        tester
            .widget<ServerModulesPage>(find.byType(ServerModulesPage))
            .cashierAction!
            .id,
        request.id,
        reason:
            'Main shortcuts must not start another action inside a business page',
      );
      expect(scripts.last, contains('"action":"${entry.value.name}"'));
      expect(scripts.last, contains('"roomId":"room-2"'));
      expect(find.text('正在加载模块…'), findsOneWidget);
      await emit(
        'webMessageReceived',
        jsonEncode({
          'version': 1,
          'type': 'cashierActionReady',
          'id': request.id,
        }),
      );
      await tester.pump();
      expect(find.text('正在加载模块…'), findsNothing);
      if (entry.value == CashierAction.open) {
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pump();
        expect(
          scripts.last,
          contains('new KeyboardEvent("keydown", {key: "F5"'),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(
          scripts.last,
          contains('new KeyboardEvent("keydown", {key: "Escape"'),
        );
      }
      await emit(
        'webMessageReceived',
        jsonEncode({'version': 1, 'type': 'cashierReturn', 'id': request.id}),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('返回房间'), findsNothing);
      expect(roomReads, greaterThan(readsBefore));
    }
    expect(urls, hasLength(1), reason: 'All actions reuse one embedded page');
    await close(tester);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('冷启动业务请求等待握手，失败可重试且忽略过期完成消息', (tester) async {
    const request = CashierActionRequest(
      id: 7,
      action: CashierAction.order,
      roomId: 'room-2',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ServerModulesPage(
          session: session,
          module: null,
          cashierAction: request,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    ready = true;
    await emit('loadingStateChanged', 2);
    await tester.pump();
    await tester.pump();
    expect(scripts.last, contains('hvideoDesktopCashierAction'));
    await emit(
      'webMessageReceived',
      jsonEncode({'version': 1, 'type': 'cashierActionReady', 'id': 6}),
    );
    await tester.pump();
    expect(find.text('正在加载模块…'), findsOneWidget);
    await emit(
      'webMessageReceived',
      jsonEncode({
        'version': 1,
        'type': 'cashierActionError',
        'id': 7,
        'message': '服务器暂时不可用',
      }),
    );
    await tester.pump();
    expect(find.text('服务器暂时不可用'), findsOneWidget);
    await tester.tap(find.text('重新加载'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(
      scripts.where((script) => script.contains('"action":"order"')),
      hasLength(2),
    );
    await emit(
      'webMessageReceived',
      jsonEncode({'version': 1, 'type': 'cashierActionReady', 'id': 7}),
    );
    await tester.pump();
    expect(find.text('正在加载模块…'), findsNothing);
    await close(tester);
  });
}
