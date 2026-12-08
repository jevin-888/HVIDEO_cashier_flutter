import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hvideo_cashier/src/controllers/session_controller.dart';
import 'package:hvideo_cashier/src/models/models.dart';
import 'package:hvideo_cashier/src/pages/cashier_page.dart';
import 'package:hvideo_cashier/src/pages/server_modules_page.dart';

void main() {
  test('登录使用保存的模块权限，空权限不退回全部，管理员拥有全部', () {
    final session = SessionController();
    for (final value in [
      '["member"]',
      ['member'],
    ]) {
      session.employee = Employee.fromJson({
        'roleId': 'cashier',
        'extraPermissions': value,
      });
      expect(session.canAccessModule('member'), isTrue);
      expect(session.canAccessModule('cashier'), isFalse);
      expect(session.canAccessModule('system'), isFalse);
    }
    session.employee = Employee.fromJson({
      'roleId': 'cashier',
      'extraPermissions': '[]',
    });
    expect(session.canAccessModule('cashier'), isFalse);
    session.employee = Employee.fromJson({
      'roleId': 'admin',
      'extraPermissions': '[]',
    });
    expect(session.canAccessModule('system'), isTrue);
    session.logout();
    expect(session.canAccessModule('member'), isFalse);
    session.dispose();
  });

  testWidgets('原生菜单仅显示授权模块，并直接进入第一个授权页面', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = SessionController();
    session.apiClient.configure(baseUrl: 'http://cashier.test/api/v1');
    session.employee = Employee.fromJson({
      'id': 'limited',
      'employeeNo': '1001',
      'name': '会员员工',
      'roleId': 'cashier',
      'extraPermissions': '["member"]',
    });
    await tester.pumpWidget(MaterialApp(home: CashierPage(session: session)));
    await tester.pump();
    expect(find.text('会员管理'), findsOneWidget);
    for (final label in ['前台收银', '预定管理', '库存管理', '财务报表', '基础设置', '系统管理']) {
      expect(find.text(label), findsNothing);
    }
    expect(
      tester.widget<ServerModulesPage>(find.byType(ServerModulesPage)).module,
      'member',
    );
    expect(find.textContaining('服务呼叫'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    session.dispose();
  });

  testWidgets('未勾选模块的员工显示未授权说明，不进入业务页面', (tester) async {
    final session = SessionController();
    session.employee = Employee.fromJson({
      'roleId': 'cashier',
      'extraPermissions': '[]',
    });
    await tester.pumpWidget(MaterialApp(home: CashierPage(session: session)));
    expect(find.text('当前账号未授权任何模块，请联系管理员'), findsOneWidget);
    expect(find.byType(ServerModulesPage), findsNothing);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
}
