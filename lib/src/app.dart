import 'package:flutter/material.dart';

import 'controllers/session_controller.dart';
import 'i18n/app_localization.dart';
import 'pages/cashier_page.dart';
import 'pages/login_page.dart';
import 'theme/app_theme.dart';

class HVideoCashierApp extends StatefulWidget {
  const HVideoCashierApp({super.key});

  @override
  State<HVideoCashierApp> createState() => _HVideoCashierAppState();
}

class _HVideoCashierAppState extends State<HVideoCashierApp> {
  late final SessionController _session;

  @override
  void initState() {
    super.initState();
    _session = SessionController();
    _session.initialize();
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: translate('HVideo 收银系统', _session.language),
      theme: buildAppTheme(),
      scrollBehavior: const _NoScrollbarBehavior(),
      home: AnimatedBuilder(
        animation: _session,
        builder: (context, _) {
          if (!_session.initialized) return const _StartupView();
          final child = !_session.isLoggedIn
              ? LoginPage(session: _session)
              : CashierPage(session: _session);
          return AppLanguageScope(
            language: _session.language,
            onChanged: (language) => _session.setLanguage(language),
            child: child,
          );
        },
      ),
    );
  }
}

class _StartupView extends StatelessWidget {
  const _StartupView();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _NoScrollbarBehavior extends MaterialScrollBehavior {
  const _NoScrollbarBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
