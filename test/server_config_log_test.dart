import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/storage/server_ini_store.dart';
import 'package:hvideo_cashier/src/services/server_discovery.dart';
import 'package:hvideo_cashier/src/services/diagnostic_log.dart';

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('cashier-config-test-');
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('INI兼容BOM、注释、空配置、主机名、HTTPS和非默认端口', () {
    expect(ServerIniStore.parse('[server]\naddress='), isNull);
    expect(ServerIniStore.parse(''), isNull);
    expect(
      ServerIniStore.parse('[server]\naddress=192.168.1.2'),
      'http://192.168.1.2:9898/api/v1',
    );
    expect(
      ServerIniStore.parse(
        '\uFEFF;comment\r\n[SERVER]\r\naddress = 192.168.1.2:9988\r\n',
      ),
      'http://192.168.1.2:9988/api/v1',
    );
    expect(
      ServerIniStore.parse(
        '[server]\naddress=https://server.local:9443/api/v1/',
      ),
      'https://server.local:9443/api/v1',
    );
    for (final value in [
      'http://',
      'ftp://server',
      'http://user:password@server',
      'http://server:0',
      'http://server:65536',
      'http://server?token=secret',
      'http://server/#secret',
      'http://server/unrelated',
      'bad host',
    ]) {
      expect(
        () => ServerIniStore.parse('[server]\naddress=$value'),
        throwsFormatException,
      );
    }
    expect(
      () => ServerIniStore.parse('[server]\naddress=a\naddress=b'),
      throwsFormatException,
    );
  });

  test('手动地址探测超时会记录明确事件', () async {
    final events = <String>[];
    final discovery = ServerDiscovery(
      manualAddress: () async => 'http://192.0.2.20:9898/api/v1',
      requestTimeout: const Duration(milliseconds: 20),
      searchTimeout: const Duration(milliseconds: 20),
      log: (event, _) => events.add(event),
      localInterfaces: () async => throw StateError('must not broadcast'),
      clientFactory: () => MockClient((_) => Completer<http.Response>().future),
    );
    addTearDown(discovery.cancel);
    expect(
      await discovery.discover(preferredBaseUrl: 'http://cached.test'),
      isEmpty,
    );
    expect(discovery.lastFailureReason, 'timeout');
    expect(events, contains('config.manual'));
    expect(events, contains('http.probe_timeout'));
    expect(
      events.indexOf('http.probe_timeout'),
      lessThan(events.indexOf('discovery.finish')),
    );
  });

  test('实际HTTP无响应时同长发现超时不抢先关闭连接', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((_) {});
    final events = <String>[];
    final discovery = ServerDiscovery(
      manualAddress: () async => 'http://127.0.0.1:${server.port}/api/v1',
      requestTimeout: const Duration(milliseconds: 150),
      searchTimeout: const Duration(milliseconds: 150),
      log: (event, _) => events.add(event),
    );
    addTearDown(discovery.cancel);
    expect(await discovery.discover(preferredBaseUrl: ''), isEmpty);
    expect(discovery.lastFailureReason, 'timeout');
    expect(events, contains('http.probe_timeout'));
    expect(events, isNot(contains('http.probe_failed')));
    expect(
      events.indexOf('http.probe_timeout'),
      lessThan(events.indexOf('discovery.finish')),
    );
  });

  test('手动INI优先于缓存且无需UDP，新地址保存后重连立即生效', () async {
    final file = File('${temp.path}/config.ini');
    final store = ServerIniStore(file: file);
    expect(await store.load(), isNull);
    await file.writeAsString('[server]\naddress=http://192.0.2.20:9988');
    final requests = <String>[];
    final events = <String>[];
    final discovery = ServerDiscovery(
      manualAddress: store.load,
      log: (event, _) => events.add(event),
      localInterfaces: () async =>
          throw StateError('manual must not broadcast'),
      clientFactory: () => MockClient((request) async {
        requests.add(request.url.toString());
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'machineCode': 'server',
              'licensePath': 'license',
              'valid': true,
              'status': 'active',
              'message': '',
            },
          }),
          200,
        );
      }),
    );
    addTearDown(discovery.cancel);
    final first = await discovery.discover(
      preferredBaseUrl: 'http://127.0.0.1:9898',
    );
    expect(first.single.baseUrl, 'http://192.0.2.20:9988/api/v1');
    await file.writeAsString('[server]\naddress=https://server.local:9443');
    final second = await discovery.discover(
      preferredBaseUrl: first.single.baseUrl,
      preferSaved: false,
    );
    expect(second.single.baseUrl, 'https://server.local:9443/api/v1');
    expect(requests, [
      'http://192.0.2.20:9988/api/v1/license/status',
      'https://server.local:9443/api/v1/license/status',
    ]);
    expect(events.where((event) => event == 'config.manual'), hasLength(2));
    expect(events, contains('http.verified'));
    expect(events, isNot(contains('network.enumeration_failed')));
  });

  test('错误INI和手动端点失败不偷偷切换其他服务器，并记录原因', () async {
    final events = <Map<String, Object?>>[];
    Future<void> check(
      Future<String?> Function() loader,
      String expected,
    ) async {
      events.clear();
      final discovery = ServerDiscovery(
        manualAddress: loader,
        log: (event, data) => events.add({'event': event, ...data}),
        localInterfaces: () async => throw StateError('must not broadcast'),
        clientFactory: () =>
            MockClient((request) async => http.Response('unavailable', 503)),
      );
      expect(
        await discovery.discover(preferredBaseUrl: 'http://cached.test'),
        isEmpty,
      );
      discovery.cancel();
      expect(events.map((e) => e['event']), contains(expected));
      expect(
        events.map((e) => e['event']),
        isNot(contains('config.automatic')),
      );
    }

    await check(
      () async => throw const FormatException('secret-text-not-logged'),
      'config.ini_error',
    );
    expect(jsonEncode(events), isNot(contains('secret-text')));
    await check(() async => 'http://manual.test/api/v1', 'http.status_error');
    expect(
      events.firstWhere((e) => e['event'] == 'http.status_error')['status'],
      503,
    );
  });

  test('日志顺序写入、轮转，目录不能写时回退用户目录', () async {
    final directory = Directory('${temp.path}/logs');
    final log = DiagnosticLog(directory: directory, maxBytes: 1);
    log.write('first');
    log.write('second');
    log.write('third');
    await log.flush();
    expect(
      jsonDecode(
        await File('${directory.path}/cashier.log').readAsString(),
      )['event'],
      'third',
    );
    expect(
      jsonDecode(
        await File('${directory.path}/cashier.previous.log').readAsString(),
      )['event'],
      'second',
    );
    expect(await directory.list().length, 2);
    final blocked = File('${temp.path}/blocked');
    await blocked.writeAsString('file not directory');
    final fallback = Directory('${temp.path}/fallback');
    final fallbackLog = DiagnosticLog(
      directory: Directory(blocked.path),
      fallbackDirectory: fallback,
    );
    fallbackLog.write('fallback');
    await fallbackLog.flush();
    expect(
      await File('${fallback.path}/cashier.log').readAsString(),
      contains('fallback'),
    );
  });

  test('API错误日志不保存密码Token响应体和URL查询', () async {
    final log = DiagnosticLog(directory: Directory('${temp.path}/logs'));
    final api = ApiClient(
      log: log.write,
      httpClient: MockClient(
        (_) async =>
            http.Response('{"code":401,"message":"response-secret"}', 401),
      ),
    );
    api.configure(
      baseUrl: 'http://server.test:9988/api/v1',
      token: 'token-secret',
    );
    await expectLater(
      api.login(employeeNo: 'employee-secret', password: 'password-secret'),
      throwsA(isA<ApiException>()),
    );
    await log.flush();
    final text = await File('${temp.path}/logs/cashier.log').readAsString();
    expect(text, contains('api.rejected'));
    for (final value in [
      'response-secret',
      'token-secret',
      'employee-secret',
      'password-secret',
    ]) {
      expect(text, isNot(contains(value)));
    }
    expect(
      DiagnosticLog.endpoint(
        'http://user:secret@server.test:9988/private?token=secret#secret',
      ),
      'http://server.test:9988',
    );
    api.close();
  });
}
