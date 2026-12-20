import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ecohub_android/utils/server_config_manager.dart';
import 'package:ecohub_android/pages/splash_page.dart';
import 'package:ecohub_android/pages/main_scaffold_page.dart';
import 'package:ecohub_android/utils/source_guard.dart';
import 'package:ecohub_android/components/notice_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SplashPage Layout & Entry Pipeline Tests', () {
    testWidgets('SplashPage renders StartIconImage and EcoHub title and replaces to server_config when no url', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await ServerConfigManager.instance.init();

      await tester.pumpWidget(
        MaterialApp(
          initialRoute: '/',
          routes: {
            '/': (_) => const SplashPage(),
            '/server_config': (_) => const Scaffold(body: Text('Server Config Page')),
          },
        ),
      );

      // Initial frame renders splash UI
      expect(find.text('EcoHub'), findsOneWidget);
      expect(find.text('正在接入服务...'), findsOneWidget);

      // Advance time beyond minSplashTime (800ms)
      await tester.pump(const Duration(milliseconds: 850));
      await tester.pumpAndSettle();

      // Should have navigated to /server_config
      expect(find.text('Server Config Page'), findsOneWidget);
    });
  });

  group('MainScaffoldPage Notice Session Persistence Tests', () {
    testWidgets('Notice dialog dismissed in session is remembered', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                NoticeDialog(
                  title: '站点公告',
                  content: '欢迎使用 EcoHub',
                  onClose: () {
                    dismissed = true;
                  },
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('站点公告'), findsOneWidget);
      expect(find.text('欢迎使用 EcoHub'), findsOneWidget);
      expect(find.text('我知道了'), findsOneWidget);

      // Click "我知道了"
      await tester.tap(find.text('我知道了'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(dismissed, isTrue);
    });

    test('MainScaffoldPage resetNoticeSession and SourceGuard cooldown', () async {
      MainScaffoldPage.resetNoticeSession();
      SourceGuard.markReconnectedCooldown(const Duration(milliseconds: 50));
      expect(SourceGuard.skipCount, 1);
      SourceGuard.intercept();
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(SourceGuard.skipCount, 0);
    });

    test('SourceGuard 重复进入 cooldown 不会累加 skipCount', () async {
      SourceGuard.markReconnectedCooldown(const Duration(milliseconds: 80));
      expect(SourceGuard.skipCount, 1);
      SourceGuard.markReconnectedCooldown(const Duration(milliseconds: 80));
      expect(SourceGuard.skipCount, 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(SourceGuard.skipCount, 0);
    });
  });
}
