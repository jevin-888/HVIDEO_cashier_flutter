import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hvideo_cashier/src/services/server_discovery.dart';
import 'package:hvideo_cashier/src/storage/app_config_store.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';

http.Response serverResponse(String machineCode, {bool valid = true}) =>
    http.Response(
      jsonEncode({
        'code': 0,
        'message': 'success',
        'data': {
          'status': valid ? 'valid' : 'missing',
          'valid': valid,
          'message': '',
          'machineCode': machineCode,
          'licensePath': 'server.lic',
        },
      }),
      200,
    );

final _loopback = DiscoveryInterface(
  address: InternetAddress.loopbackIPv4,
  broadcast: InternetAddress.loopbackIPv4,
);

Map<String, dynamic> offer(Map<String, dynamic> query, {int port = 9988}) => {
  'type': 'hvideo_server',
  'protocol': 'cashier_discover',
  'protocol_version': '1.0',
  'device_role': 'server',
  'app_id': 'com.hvideo.server',
  'requestId': query['requestId'],
  'serverPort': port,
};

final _replies =
    <RawDatagramSocket, List<({List<int> data, Datagram target})>>{};

void _flushReplies(RawDatagramSocket socket) {
  final queue = _replies[socket]!;
  while (queue.isNotEmpty) {
    final reply = queue.first;
    if (socket.send(reply.data, reply.target.address, reply.target.port) == 0) {
      socket.writeEventsEnabled = true;
      return;
    }
    queue.removeAt(0);
  }
  socket.writeEventsEnabled = false;
}

Future<RawDatagramSocket> responder(
  void Function(RawDatagramSocket, Datagram, Map<String, dynamic>) onQuery,
) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  _replies[socket] = [];
  addTearDown(() {
    socket.close();
    _replies.remove(socket);
  });
  socket.listen((event) {
    if (event == RawSocketEvent.write) {
      _flushReplies(socket);
      return;
    }
    if (event != RawSocketEvent.read) return;
    Datagram? packet;
    while ((packet = socket.receive()) != null) {
      onQuery(
        socket,
        packet!,
        jsonDecode(utf8.decode(packet.data)) as Map<String, dynamic>,
      );
    }
  });
  return socket;
}

void sendOffer(RawDatagramSocket socket, Datagram target, Object value) {
  final bytes = utf8.encode(jsonEncode(value));
  _replies[socket]!.add((data: bytes, target: target));
  _flushReplies(socket);
}

ServerDiscovery udpDiscovery(
  RawDatagramSocket server,
  http.Client Function() clients, {
  Future<List<DiscoveryInterface>> Function()? interfaces,
  Duration timeout = const Duration(seconds: 1),
}) => ServerDiscovery(
  manualAddress: () async => null,
  log: (_, _) {},
  udpPort: server.port,
  localInterfaces: interfaces ?? () async => [_loopback],
  clientFactory: clients,
  retryInterval: const Duration(milliseconds: 20),
  searchTimeout: timeout,
  requestTimeout: const Duration(milliseconds: 300),
);

void main() {
  test('缓存地址超时后仍执行UDP发现且等待已收到回复的HTTP校验', () async {
    final server = await responder(
      (socket, packet, query) => sendOffer(socket, packet, offer(query)),
    );
    final events = <String>[];
    final discovery = ServerDiscovery(
      manualAddress: () async => null,
      localInterfaces: () async => [_loopback],
      udpPort: server.port,
      searchTimeout: const Duration(milliseconds: 100),
      requestTimeout: const Duration(milliseconds: 250),
      log: (event, _) => events.add(event),
      clientFactory: () => MockClient((request) async {
        if (request.url.host == '192.0.2.10') {
          return Completer<http.Response>().future;
        }
        await Future<void>.delayed(const Duration(milliseconds: 180));
        return serverResponse('recovered');
      }),
    );
    addTearDown(discovery.cancel);
    final result = await discovery.discover(
      preferredBaseUrl: 'http://192.0.2.10:9898',
    );
    expect(result.single.machineCode, 'recovered');
    expect(
      events,
      containsAllInOrder([
        'http.probe_timeout',
        'network.interfaces',
        'udp.sent',
        'http.verified',
        'discovery.finish',
      ]),
    );
    expect(discovery.lastFailureReason, isNull);
  });

  test('上一轮取消后的失败不能覆盖重连成功状态', () async {
    final pending = Completer<http.Response>();
    final started = Completer<void>();
    var requests = 0;
    final discovery = ServerDiscovery(
      manualAddress: () async => 'http://server.test:9898/api/v1',
      log: (_, _) {},
      clientFactory: () => MockClient((_) {
        if (requests++ == 0) {
          started.complete();
          return pending.future;
        }
        return Future.value(serverResponse('new'));
      }),
    );
    addTearDown(discovery.cancel);
    final first = discovery.discover(preferredBaseUrl: '');
    await started.future;
    expect(
      (await discovery.discover(preferredBaseUrl: '')).single.machineCode,
      'new',
    );
    pending.completeError(const SocketException('old attempt'));
    expect(await first, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(discovery.lastFailureReason, isNull);
  });

  test('新配置和空地址不再回退到127.0.0.1', () {
    expect(const AppConfig().serverBaseUrl, isEmpty);
    expect(AppConfig.fromJson({}).serverBaseUrl, isEmpty);
    expect(ApiClient.normalizeBaseUrl(''), isEmpty);
  });

  test('优先校验保存的HTTPS地址，不广播且不发送凭据', () async {
    var enumerated = false;
    final discovery = ServerDiscovery(
      manualAddress: () async => null,
      log: (_, _) {},
      localInterfaces: () async {
        enumerated = true;
        return [];
      },
      clientFactory: () => MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          'https://cashier.example:9988/api/v1/license/status',
        );
        expect(request.headers.containsKey('Authorization'), isFalse);
        expect(request.followRedirects, isFalse);
        return serverResponse('server-a', valid: false);
      }),
    );
    addTearDown(discovery.cancel);
    final result = await discovery.discover(
      preferredBaseUrl: 'https://cashier.example:9988',
    );
    expect(result.single.baseUrl, 'https://cashier.example:9988/api/v1');
    expect(enumerated, isFalse);
  });

  test('实际UDP发现采用回包来源IP及非默认端口，只验证回复的HTTP端点', () async {
    final queries = <Map<String, dynamic>>[];
    final server = await responder((socket, packet, query) {
      queries.add(query);
      expect(packet.port, isNot(socket.port));
      sendOffer(socket, packet, {
        ...offer(query),
        'serverIp': '192.0.2.99',
        'loginUrl': 'http://192.0.2.99:1/fake',
      });
    });
    final visited = <String>[];
    final discovery = udpDiscovery(
      server,
      () => MockClient((request) async {
        visited.add(request.url.toString());
        return serverResponse('actual-server');
      }),
    );
    addTearDown(discovery.cancel);
    final result = await discovery.discover(preferredBaseUrl: '');
    expect(result.single.baseUrl, 'http://127.0.0.1:9988/api/v1');
    expect(visited, ['http://127.0.0.1:9988/api/v1/license/status']);
    expect(
      queries.first.keys,
      unorderedEquals(['type', 'protocol', 'protocol_version', 'requestId']),
    );
    expect(queries.first['type'], 'hvideo_cashier');
    expect(queries.first['protocol'], 'discover');
    expect(queries.first['protocol_version'], '1.0');
    expect(queries.first['requestId'], matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  test('原地址失效后UDP发现新地址，故障网卡不阻止其他网卡', () async {
    final server = await responder(
      (socket, packet, query) => sendOffer(socket, packet, offer(query)),
    );
    final visited = <String>[];
    final discovery = udpDiscovery(
      server,
      () => MockClient((request) async {
        visited.add(request.url.authority);
        return request.url.host == '192.0.2.10'
            ? http.Response('', 503)
            : serverResponse('moved');
      }),
      interfaces: () async => [
        DiscoveryInterface(
          address: InternetAddress('192.0.2.99'),
          broadcast: InternetAddress('192.0.2.255'),
        ),
        _loopback,
      ],
    );
    addTearDown(discovery.cancel);
    final result = await discovery.discover(
      preferredBaseUrl: 'http://192.0.2.10:9898',
    );
    expect(result.single.machineCode, 'moved');
    expect(visited, ['192.0.2.10:9898', '127.0.0.1:9988']);
  });

  test('丢弃前两个请求后第三次重试成功，无持续广播', () async {
    var count = 0;
    final ids = <String>{};
    final server = await responder((socket, packet, query) {
      count++;
      ids.add(query['requestId'] as String);
      if (count == 3) sendOffer(socket, packet, offer(query));
    });
    final discovery = udpDiscovery(
      server,
      () => MockClient((_) async => serverResponse('retry')),
    );
    addTearDown(discovery.cancel);
    expect(
      (await discovery.discover(preferredBaseUrl: '')).single.machineCode,
      'retry',
    );
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(count, 3);
    expect(ids, hasLength(1));
  });

  test('重连产生新请求ID，无响应只发三次且不尝试默认HTTP地址', () async {
    var count = 0;
    final ids = <String>{};
    final server = await responder((socket, packet, query) {
      count++;
      ids.add(query['requestId'] as String);
    });
    final visited = <String>[];
    final discovery = udpDiscovery(
      server,
      () => MockClient((request) async {
        visited.add(request.url.toString());
        return serverResponse('unexpected');
      }),
    );
    addTearDown(discovery.cancel);
    expect(await discovery.discover(preferredBaseUrl: ''), isEmpty);
    expect(await discovery.discover(preferredBaseUrl: ''), isEmpty);
    expect(count, 6);
    expect(ids, hasLength(2));
    expect(visited, isEmpty);
  });

  test('拒绝错误请求ID、播放器、旧版本、伪端口和畸形UDP报文', () async {
    final invalid = <String, Object?>{
      'requestId': 'a' * 32,
      'type': 'hvideo',
      'protocol': 'online_vod',
      'protocol_version': '2.0',
      'device_role': 'player',
      'app_id': 'com.hsvj.engine',
    };
    final server = await responder((socket, packet, query) {
      for (final entry in invalid.entries) {
        sendOffer(socket, packet, {...offer(query), entry.key: entry.value});
      }
      for (final port in [0, 65536, '9988', 99.5, null]) {
        sendOffer(socket, packet, {...offer(query), 'serverPort': port});
      }
      socket.send([255, 254, 0], packet.address, packet.port);
      sendOffer(socket, packet, offer(query, port: 9999));
    });
    final visited = <int>[];
    final discovery = udpDiscovery(
      server,
      () => MockClient((request) async {
        visited.add(request.url.port);
        return serverResponse('valid');
      }),
    );
    addTearDown(discovery.cancel);
    expect(
      (await discovery.discover(preferredBaseUrl: '')).single.machineCode,
      'valid',
    );
    expect(visited, [9999]);
  });

  test('重复UDP按端点合并HTTP验证，多地址按机器码合并', () async {
    final server = await responder((socket, packet, query) {
      for (final port in [9988, 9988, 9999]) {
        sendOffer(socket, packet, offer(query, port: port));
      }
    });
    final visited = <int>[];
    final discovery = udpDiscovery(
      server,
      () => MockClient((request) async {
        visited.add(request.url.port);
        return serverResponse('one-machine');
      }),
    );
    addTearDown(discovery.cancel);
    final result = await discovery.discover(
      preferredBaseUrl: '',
      preferSaved: false,
    );
    expect(result, hasLength(1));
    expect(visited, unorderedEquals([9988, 9999]));
  });

  test('HTTP不可达或返回播放器/网页/旧字段时不标记服务器可用', () async {
    final server = await responder(
      (socket, packet, query) => sendOffer(socket, packet, offer(query)),
    );
    for (final body in [
      'OK',
      '<html>Welcome</html>',
      '{"ok":true,"data":{"machineCode":"player"}}',
      '{"code":0,"data":{"machine_code":"old"}}',
      '{"code":40301,"data":{}}',
    ]) {
      final discovery = udpDiscovery(
        server,
        () => MockClient((_) async => http.Response(body, 200)),
      );
      addTearDown(discovery.cancel);
      expect(await discovery.discover(preferredBaseUrl: ''), isEmpty);
    }
    final discovery = udpDiscovery(
      server,
      () => MockClient((_) => Completer<http.Response>().future),
    );
    addTearDown(discovery.cancel);
    expect(await discovery.discover(preferredBaseUrl: ''), isEmpty);
  });

  test('网卡枚举失败返回未连接，不回退扫描', () async {
    final discovery = ServerDiscovery(
      manualAddress: () async => null,
      log: (_, _) {},
      localInterfaces: () async => throw const SocketException('offline'),
      clientFactory: () => throw StateError('must not probe HTTP'),
    );
    addTearDown(discovery.cancel);
    expect(await discovery.discover(preferredBaseUrl: ''), isEmpty);
  });

  test('取消后立即结束，丢弃迟到HTTP且停止UDP重试', () async {
    var packets = 0;
    final server = await responder((socket, packet, query) {
      packets++;
      sendOffer(socket, packet, offer(query));
    });
    final pendingResponse = Completer<http.Response>();
    final received = Completer<void>();
    final discovery = udpDiscovery(
      server,
      () => MockClient((_) {
        if (!received.isCompleted) received.complete();
        return pendingResponse.future;
      }),
    );
    addTearDown(discovery.cancel);
    final pending = discovery.discover(preferredBaseUrl: '');
    await received.future;
    discovery.cancel();
    pendingResponse.complete(serverResponse('late'));
    expect(await pending, isEmpty);
    final count = packets;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(packets, count);
  });
}
