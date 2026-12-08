import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/controllers/cashier_controller.dart';
import 'package:hvideo_cashier/src/models/models.dart';

http.Response response(dynamic data) =>
    http.Response(jsonEncode({'code': 0, 'data': data}), 200);

void main() {
  test('预订房态读取服务器，使用/维护优先，取消及过期恢复空闲', () async {
    var cancelled = false;
    final requests = <String>[];
    final api = ApiClient(
      httpClient: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/rooms')) {
          return response([
            for (final id in [
              'reserved',
              'using',
              'maintenance',
              'expired',
              'opened',
            ])
              {
                'id': id,
                'status': id == 'using'
                    ? 1
                    : id == 'maintenance'
                    ? 2
                    : 0,
              },
          ]);
        }
        return response([
          for (final id in [
            'reserved',
            'using',
            'maintenance',
            'expired',
            'opened',
          ])
            {
              'room_id': id,
              'status': cancelled
                  ? 'cancelled'
                  : id == 'opened'
                  ? 'opened'
                  : 'reserved',
              'reservation_time': DateTime.now()
                  .add(Duration(hours: id == 'expired' ? -7 : 1))
                  .toIso8601String(),
            },
        ]);
      }),
    );
    api.configure(baseUrl: 'http://cashier.test/api/v1');
    final rooms = await api.getRooms();
    expect(requests, contains('/api/v1/admin/reservations'));
    expect(rooms.map((room) => room.businessState), [
      RoomBusinessState.reserved,
      RoomBusinessState.using,
      RoomBusinessState.maintenance,
      RoomBusinessState.idle,
      RoomBusinessState.idle,
    ]);
    cancelled = true;
    expect((await api.getRooms()).first.businessState, RoomBusinessState.idle);
    api.close();
  });

  test('应收金额严格读取 payableAmount，零元账单不回退到房费', () {
    expect(
      BillingSession.fromJson({
        'roomAmount': 60,
        'beverageAmount': 10,
        'payableAmount': 65,
      }).totalAmount,
      65,
    );
    expect(
      BillingSession.fromJson({
        'roomAmount': 60,
        'payableAmount': 0,
      }).totalAmount,
      0,
    );
  });

  test('快速切房丢弃旧账单，搜索无结果清空选择和账单', () async {
    final pending = <String, Completer<http.Response>>{};
    final controller = CashierController(
      ApiClient(
        httpClient: MockClient((request) {
          final id = request.url.queryParameters['roomId']!;
          return (pending[id] = Completer<http.Response>()).future;
        }),
      ),
    );
    controller.rooms = [
      for (final id in ['A', 'B'])
        Room.fromJson({'id': id, 'name': id, 'status': 1}),
    ];
    controller.selectRoom('A');
    await Future<void>.delayed(Duration.zero);
    controller.selectRoom('B');
    await Future<void>.delayed(Duration.zero);
    pending['B']!.complete(
      response({'id': 'bill-B', 'roomId': 'B', 'payableAmount': 20}),
    );
    await Future<void>.delayed(Duration.zero);
    pending['A']!.complete(
      response({'id': 'bill-A', 'roomId': 'A', 'payableAmount': 999}),
    );
    await Future<void>.delayed(Duration.zero);
    expect(controller.selectedBill!.roomId, 'B');
    controller.setKeyword('不存在');
    expect(controller.selectedRoom, isNull);
    expect(controller.selectedBill, isNull);
    expect(controller.billLoading, isFalse);
    controller.dispose();
  });

  test('已有房间时断线不能显示已连接，迟到刷新在退出后不通知', () async {
    var fail = false;
    final controller = CashierController(
      ApiClient(
        httpClient: MockClient((request) async {
          if (fail) return http.Response('unavailable', 503);
          return response(
            request.url.path.endsWith('/rooms')
                ? [
                    {'id': 'A', 'status': 0},
                  ]
                : [],
          );
        }),
      ),
    );
    await controller.refresh();
    expect(controller.connected, isTrue);
    fail = true;
    await controller.refresh(silent: true);
    expect(controller.rooms, isNotEmpty);
    expect(controller.connected, isFalse);
    controller.dispose();
    final pending = Completer<http.Response>();
    final closing = CashierController(
      ApiClient(httpClient: MockClient((_) => pending.future)),
    );
    final initialization = closing.initialize();
    closing.dispose();
    pending.complete(response([]));
    await initialization;
  });
}
