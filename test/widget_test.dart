// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ovolo/main.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  testWidgets('Counter increments smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const MyApp());

    // Verify that our counter starts at 0.
    expect(find.text('0'), findsOneWidget);
    expect(find.text('1'), findsNothing);

    // Tap the '+' icon and trigger a frame.
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();

    // Verify that our counter has incremented.
    expect(find.text('0'), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });
  testWidgets('startup passes initialized dependencies to the normal app', (
    tester,
  ) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);
    var calls = 0;
    final app = await initializeApp(
      openDependencies: () async {
        calls++;
        return deps;
      },
    );
    expect(calls, 1);
    expect((app as MyApp).dependencies, same(deps));
    await tester.pumpWidget(app);
    expect(find.text('0'), findsOneWidget);
    expect(find.textContaining('Unable to start Ovolo'), findsNothing);
  });

  testWidgets('startup failure displays an error instead of the counter', (
    tester,
  ) async {
    final failure = StateError('Simulated database failure');
    final app = await initializeApp(
      openDependencies: () async => throw failure,
    );
    expect(tester.takeException(), same(failure));
    await tester.pumpWidget(app);
    expect(find.textContaining('Unable to start Ovolo'), findsOneWidget);
    expect(find.byType(MyHomePage), findsNothing);
  });
}
