import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/controllers/service_calls_controller.dart';

Map<String, dynamic> call(String id) => {
  'id': id,
  'roomId': 'room-1',
  'roomName': 'VIP888',
  'callType': 'call',
  'callNote': '需要服务',
  'status': 0,
  'createdAt': '2026-09-17 10:00:00',
};

Future<void> until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 6));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('等待状态超时');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class Server {
  late HttpServer http;
  final sockets = <WebSocket>[];
  final requests = <String>[];
  final auth = <String?>[];
  List<Map<String, dynamic>> pending = [];
  bool failComplete = false;
  Completer<void>? holdList;

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      auth.add(request.headers.value('Authorization'));
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        final socket = await WebSocketTransformer.upgrade(request);
        sockets.add(socket);
        socket.listen((_) {});
        return;
      }
      dynamic data;
      if (request.uri.path == '/api/v1/admin/service-calls') {
        data = List.of(pending);
        final gate = holdList;
        holdList = null;
        if (gate != null) await gate.future;
      } else if (request.uri.path == '/api/v1/admin/service-types') {
        data = [
          {'id': 'call', 'name': '呼叫服务员'},
        ];
      } else if (request.method == 'PUT' &&
          request.uri.path.endsWith('/complete')) {
        if (failComplete) {
          request.response.statusCode = 500;
          request.response.write(
            jsonEncode({'code': 500, 'message': 'test failure'}),
          );
          await request.response.close();
          return;
        }
        final id = request.uri.path.split('/')[5];
        pending.removeWhere((item) => item['id'] == id);
        push('service_call_completed', {'id': id});
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'code': 0, 'data': data}));
      await request.response.close();
    });
  }

  void push(String type, Map<String, dynamic> data) {
    for (final socket in sockets.where((s) => s.readyState == WebSocket.open)) {
      socket.add(jsonEncode({'type': type, 'data': data}));
    }
  }

  Future<void> close() async {
    for (final socket in sockets) {
      await socket.close();
    }
    await http.close(force: true);
  }
}

void main() {
  late Server server;
  late ApiClient api;
  late ServiceCallsController controller;
  late List<String> alerts;

  setUp(() async {
    server = Server();
    await server.start();
    api = ApiClient()
      ..configure(
        baseUrl: 'http://127.0.0.1:${server.http.port}/api/v1',
        token: 'test-token',
      );
    alerts = [];
    controller = ServiceCallsController(
      api,
      onNewCall: (call) => alerts.add(call.id),
    );
  });
  tearDown(() async {
    controller.dispose();
    api.close();
    await server.close();
  });

  test('登录补取呼叫，真实 WebSocket 推送去重，完成调用原 API', () async {
    server.pending = [call('old')];
    controller.start();
    await until(
      () =>
          controller.connected &&
          controller.calls.length == 1 &&
          controller.typeName('call') == '呼叫服务员',
    );
    expect(alerts, isEmpty);
    server.pending.add(call('new'));
    server.push('service_call_new', call('new'));
    server.push('service_call_new', call('new'));
    await until(() => controller.calls.length == 2);
    expect(alerts, ['new']);
    await controller.complete('new');
    expect(controller.calls.map((c) => c.id), ['old']);
    expect(
      server.requests,
      contains('PUT /api/v1/admin/service-calls/new/complete'),
    );
    expect(
      server.requests.any((r) => r.startsWith('GET /ws/admin-cashier-native-')),
      isTrue,
    );
    expect(server.auth.every((value) => value == 'Bearer test-token'), isTrue);
  });

  test('真实服务编号在类型表未到达时也有名称，WebSocket逐条保留服务类型', () async {
    const types = {
      'svc-call': '呼叫服务',
      'svc-cup': '送杯子',
      'svc-clean': '清洁',
      'svc-bill': '买单',
      'svc-ice': '送冰块',
    };
    for (final entry in types.entries) {
      expect(controller.typeName(entry.key), entry.value);
    }
    controller.start();
    await until(() => controller.connected);
    for (final type in types.keys) {
      final data = {...call(type), 'callType': type};
      server.pending.add(data);
      server.push('service_call_new', data);
      await until(() => alerts.contains(type));
      expect(
        controller.calls.singleWhere((call) => call.id == type).callType,
        type,
      );
    }
    expect(alerts.toSet(), types.keys.toSet());
  });

  test('列表请求期间新呼叫和完成事件不会被旧快照覆盖', () async {
    server.pending = [call('old')];
    controller.start();
    await until(() => controller.connected && controller.calls.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final gate = Completer<void>();
    server.holdList = gate;
    final refreshing = controller.refresh();
    await until(() => server.holdList == null);
    server.pending = [call('new')];
    server.push('service_call_completed', {'id': 'old'});
    server.push('service_call_new', call('new'));
    await until(
      () => controller.calls.length == 1 && controller.calls.first.id == 'new',
    );
    gate.complete();
    await refreshing;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(controller.calls.map((c) => c.id), ['new']);
    expect(alerts, ['new']);
  });

  test('完成失败保留待办，连接断开后自动重连并补取遗漏呼叫', () async {
    server.pending = [call('old')];
    controller.start();
    await until(() => controller.connected && controller.calls.isNotEmpty);
    server.failComplete = true;
    await expectLater(controller.complete('old'), throwsA(isA<ApiException>()));
    expect(controller.calls.single.id, 'old');
    expect(controller.completing, isEmpty);
    await server.sockets.first.close();
    await until(() => !controller.connected);
    server.pending.add(call('offline'));
    await until(() => controller.connected && controller.calls.length == 2);
    expect(server.sockets, hasLength(2));
    expect(alerts, ['offline']);
  });
}
