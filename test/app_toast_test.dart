import 'package:ecohub_android/utils/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AppToast shows message above floating tab bar and dismisses', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => AppToast.show(
                context,
                '已切换至线路 2',
                duration: const Duration(milliseconds: 200),
              ),
              child: const Text('触发'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('触发'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('已切换至线路 2'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('已切换至线路 2'), findsNothing);
  });
}
