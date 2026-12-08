import 'package:flutter_test/flutter_test.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/models/models.dart';

void main() {
  group('ApiClient.normalizeBaseUrl', () {
    test('补全协议和 API 前缀', () {
      expect(
        ApiClient.normalizeBaseUrl('127.0.0.1:9898'),
        'http://127.0.0.1:9898/api/v1',
      );
    });

    test('保留已配置的完整地址并移除末尾斜杠', () {
      expect(
        ApiClient.normalizeBaseUrl('http://127.0.0.1:9898/api/v1/'),
        'http://127.0.0.1:9898/api/v1',
      );
    });
  });

  group('Room.fromJson', () {
    test('严格映射后端房间字段', () {
      final room = Room.fromJson(const {
        'id': '192.168.1.104',
        'name': 'VIP888',
        'typeId': 1,
        'areaId': 2,
        'status': 1,
        'terminalOnline': 1,
        'roomIp': '192.168.1.104',
      });

      expect(room.id, '192.168.1.104');
      expect(room.name, 'VIP888');
      expect(room.typeId, '1');
      expect(room.areaId, '2');
      expect(room.terminalOnline, isTrue);
      expect(room.businessState, RoomBusinessState.using);
    });

    test('映射空闲和维护状态', () {
      final idle = Room.fromJson(const {'status': 0});
      final maintenance = Room.fromJson(const {'status': 2});

      expect(idle.businessState, RoomBusinessState.idle);
      expect(maintenance.businessState, RoomBusinessState.maintenance);
    });
  });
}
