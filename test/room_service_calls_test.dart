import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/controllers/service_calls_controller.dart';
import 'package:hvideo_cashier/src/models/models.dart';
import 'package:hvideo_cashier/src/widgets/room_card.dart';
import 'package:hvideo_cashier/src/widgets/room_service_call_badge.dart';

Map<String, dynamic> call(String id, String roomId) => {
  'id': id,
  'roomId': roomId,
  'callType': 'ice',
  'callNote': '需要一桶',
  'status': 0,
  'createdAt': '2026-09-17 10:00:00',
};

BoxDecoration decoration(WidgetTester tester, String roomId) =>
    tester
            .widget<Container>(
              find.byKey(ValueKey('room-card-decoration-$roomId')),
            )
            .decoration!
        as BoxDecoration;

void main() {
  for (final (compact, brightness) in [
    (true, Brightness.light),
    (false, Brightness.light),
    (true, Brightness.dark),
    (false, Brightness.dark),
  ]) {
    testWidgets('卡片闪烁与房间匹配、多条完成、远端清除及布局 compact=$compact $brightness', (
      tester,
    ) async {
      var pending = <Map<String, dynamic>>[];
      final completed = <String>[];
      var failComplete = false;
      final api = ApiClient(
        httpClient: MockClient((request) async {
          if (request.method == 'PUT') {
            if (failComplete) return http.Response('failed', 500);
            final id = request.url.pathSegments.reversed.elementAt(1);
            completed.add(id);
            pending.removeWhere((c) => c['id'] == id);
          }
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': request.method == 'PUT' ? null : pending,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final controller = ServiceCallsController(api);
      var selections = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: AnimatedBuilder(
              animation: controller,
              builder: (context, _) => Row(
                children: [
                  for (final id in ['a', 'b'])
                    SizedBox(
                      width: compact ? 130 : 150,
                      height: compact ? 105 : 120,
                      child: Builder(
                        builder: (context) {
                          final calls = controller.calls
                              .where((c) => c.roomId == id)
                              .toList();
                          return RoomCard(
                            key: ValueKey(id),
                            room: Room.fromJson({
                              'id': id,
                              'name': 'VIP$id',
                              'terminalOnline': 1,
                            }),
                            typeName: '包厢',
                            areaName: '一楼',
                            selected: false,
                            compact: compact,
                            onTap: () => selections++,
                            serviceCallBadge: calls.isEmpty
                                ? null
                                : RoomServiceCallBadge(
                                    controller: controller,
                                    calls: calls,
                                    roomName: 'VIP$id',
                                  ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      final normalA = decoration(tester, 'a');
      final normalB = decoration(tester, 'b');
      pending = [call('a1', 'a'), call('a2', 'a')];
      await controller.refresh();
      await tester.pump();
      final dim = decoration(tester, 'a');
      await tester.pump(const Duration(milliseconds: 600));
      expect(decoration(tester, 'a'), isNot(dim));
      expect(decoration(tester, 'b'), normalB);
      expect(tester.takeException(), isNull);
      expect(find.text('(2) 送冰块 · 需要一桶'), findsOneWidget);

      // Selecting the room is independent of acknowledging a call.
      await tester.tap(find.text('VIPa'));
      await tester.pump();
      expect(selections, 1);
      expect(completed, isEmpty);

      failComplete = true;
      await tester.tap(find.text('完成'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.calls.length, 2);
      expect(find.text('标记完成失败，请重试'), findsOneWidget);
      failComplete = false;
      await tester.tap(find.text('完成'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.calls.length, 1);
      expect(selections, 1);
      final remaining = decoration(tester, 'a');
      await tester.pump(const Duration(milliseconds: 300));
      expect(decoration(tester, 'a'), isNot(remaining));
      await tester.tap(find.text('完成'));
      await tester.pump();
      expect(controller.calls, isEmpty);
      expect(decoration(tester, 'a'), normalA);
      await tester.pump(const Duration(milliseconds: 600));
      expect(decoration(tester, 'a'), normalA);

      // The dialog shows only this room; remote completion restores both cards.
      pending = [call('a3', 'a'), call('b1', 'b')];
      await controller.refresh();
      await tester.pump();
      await tester.tap(find.text('送冰块 · 需要一桶').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('VIPa · 送冰块'), findsOneWidget);
      expect(find.text('VIPb · 送冰块'), findsNothing);
      pending = [];
      await controller.refresh();
      await tester.pump();
      expect(find.text('暂无待处理呼叫'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(decoration(tester, 'a'), normalA);
      expect(decoration(tester, 'b'), normalB);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      api.close();
    });
  }
}
