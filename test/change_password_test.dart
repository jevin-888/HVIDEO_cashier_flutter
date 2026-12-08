import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hvideo_cashier/src/api/api_client.dart';
import 'package:hvideo_cashier/src/widgets/change_password_dialog.dart';

void main() {
  testWidgets('修改密码支持4至8位数字字母，失败保留表单，成功关闭并使用原接口字段', (tester) async {
    final requests = <http.Request>[];
    var fail = true;
    final api = ApiClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'code': fail ? 400 : 0,
            'message': fail ? '旧密码错误' : 'ok',
            'data': null,
          }),
          fail ? 400 : 200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    api.configure(baseUrl: 'http://cashier.test/api/v1');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) =>
                  ChangePasswordDialog(api: api, employeeNo: '1001'),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), '1234');
    for (final password in ['123', '123456789', 'ab_1', '12 3', '中文密码']) {
      await tester.enterText(find.byType(TextFormField).at(2), password);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
    }
    expect(requests, isEmpty);
    for (final password in [
      '0123',
      '12345678',
      'abcd',
      'AbCdEfGh',
      '12ab',
      'Ab12Cd34',
    ]) {
      final previous = requests.length;
      await tester.enterText(find.byType(TextFormField).at(2), password);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(requests.length, previous + 1);
      expect(jsonDecode(requests.last.body)['new_password'], password);
    }
    expect(find.text('旧密码错误'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(ChangePasswordDialog), findsNothing);
    expect(requests.last.url.path, '/api/v1/auth/employee/change-password');
    expect(jsonDecode(requests.last.body), {
      'employeeNo': '1001',
      'old_password': '1234',
      'new_password': 'Ab12Cd34',
    });
    expect(requests.last.headers.containsKey('Authorization'), isFalse);
  });
}
