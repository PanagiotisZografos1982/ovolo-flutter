import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/app/app_shell.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/dashboard/dashboard_screen.dart';
import 'package:ovolo/features/expense_entry/manual_entry_screen.dart';
import 'package:ovolo/features/expense_entry/widgets/new_expense_sheet.dart';
import 'package:ovolo/features/expense_history/expense_history_screen.dart';
import 'package:ovolo/features/expense_history/widgets/expense_list_item.dart';
import 'package:ovolo/features/receipt_scan/receipt_camera.dart';
import 'package:ovolo/features/receipt_scan/receipt_confirmation_screen.dart';
import 'package:ovolo/features/receipt_scan/receipt_entry_flow.dart';
import 'package:ovolo/features/receipt_scan/receipt_scan_screen.dart';
import 'package:ovolo/features/receipt_scan/receipt_text_recognizer.dart';
import 'package:ovolo/features/receipt_scan/widgets/shutter_button.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Behaves like the real one: a stop cancels a start that is still running.
class _FakeCamera implements ReceiptCamera {
  _FakeCamera(this.photo, this.startFailure);

  final File photo;
  final ReceiptCameraFailure? startFailure;
  int starts = 0;
  int stops = 0;
  bool open = false;

  // When set, the call waits until the test completes them.
  Completer<void>? photoGate;
  Completer<void>? stopGate;

  @override
  Future<void> start() async {
    starts++;
    final failure = startFailure;
    if (failure != null) throw ReceiptCameraException(failure);
    open = true;
  }

  @override
  Widget buildPreview() => const SizedBox.expand();

  @override
  Future<String> takePhoto() async {
    await photoGate?.future;
    photo.writeAsStringSync('photo');
    return photo.path;
  }

  @override
  Future<void> stop() async {
    stops++;
    await stopGate?.future;
    open = false;
  }
}

class _FakeRecognizer implements ReceiptTextRecognizer {
  String text = '';
  int calls = 0;

  @override
  Future<String> recognize(String imagePath) async {
    calls++;
    return text;
  }
}

void main() {
  sqfliteFfiInit();

  const emptyMessage = 'Δεν υπάρχουν καταχωρημένα έξοδα.';
  const merchant = 'ΤΟ ΣΤΕΚΙ';

  final sheet = find.byType(NewExpenseSheet);
  final scan = find.byType(ReceiptScanScreen);
  final confirmation = find.byType(ReceiptConfirmationScreen);
  final manual = find.byType(ManualEntryScreen);
  final dashboard = find.byType(DashboardScreen);
  final shutter = find.byType(ShutterButton);
  final photoTile = find.text('Φωτογραφία');
  final amountInput = find.byType(TextField).at(0);
  final submit = find.widgetWithText(OvoloButton, 'Αποθήκευση καταχώρησης');

  late Directory folder;
  late List<_FakeCamera> cameras;
  late _FakeRecognizer recognizer;
  ReceiptCameraFailure? cameraFailure;

  /// The app reads the real clock, so the receipt belongs to today.
  String receipt(String total) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '$merchant\nΑΦΜ 000000000\n'
        '${two(now.day)}/${two(now.month)}/${now.year}\nΣΥΝΟΛΟ $total';
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('ovolo_receipt_flow_test');
    cameras = [];
    recognizer = _FakeRecognizer()..text = receipt('12,50');
    cameraFailure = null;
  });

  tearDown(() => folder.deleteSync(recursive: true));

  /// Lets the real database work finish until [finder] matches.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
        if (finder.evaluate().isNotEmpty) return;
      }
    });
    await tester.pumpAndSettle();
    expect(finder, findsOneWidget);
  }

  Future<void> select(WidgetTester tester, AppDestination destination) =>
      tester.runAsync(
        () => tester.tap(
          find.widgetWithText(NavigationDestination, destination.label),
        ),
      );

  /// Starts the app on an empty database and opens the new expense sheet.
  Future<AppDependencies> start(WidgetTester tester) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);
    final flow = ReceiptEntryFlow(
      createCamera: () {
        final photo = File(join(folder.path, 'photo${cameras.length}.jpg'));
        final camera = _FakeCamera(photo, cameraFailure);
        cameras.add(camera);
        return camera;
      },
      recognizer: recognizer,
      preparePhoto: (path) async {
        final prepared = File('$path.prepared.png')..writeAsStringSync('png');
        return prepared.path;
      },
    );
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: AppShell(dependencies: deps, receiptEntry: flow),
        ),
      ),
    );
    await waitFor(tester, find.text(emptyMessage));
    await select(tester, AppDestination.addExpense);
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    return deps;
  }

  Future<void> openScan(WidgetTester tester) async {
    await tester.tap(photoTile);
    await tester.pumpAndSettle();
    expect(scan, findsOneWidget);
  }

  /// Takes the photo and waits for the earlier expenses to load.
  Future<void> shoot(WidgetTester tester) async {
    await tester.runAsync(() => tester.tap(shutter));
    await waitFor(tester, submit);
    expect(confirmation, findsOneWidget);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// The photo was taken in real time, so its future also ends there.
  Future<void> settleRealTime(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> retake(WidgetTester tester) async {
    await tapVisible(
      tester,
      find.widgetWithText(OvoloButton, 'Νέα φωτογραφία'),
    );
    await settleRealTime(tester);
  }

  Future<void> chooseCoffee(WidgetTester tester) async {
    await tapVisible(tester, find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.text('Καφές').last);
    await tester.pumpAndSettle();
  }

  /// Saves and waits for the Dashboard to show the new expense.
  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(submit));
    // Only the Dashboard shows the category together with the date.
    await waitFor(tester, find.textContaining('Καφές · '));
    expect(dashboard, findsOneWidget);
    expect(sheet, findsNothing);
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
  }

  Future<void> expectMenuAndNothingStored(
    WidgetTester tester,
    AppDependencies deps,
  ) async {
    expect(scan, findsNothing);
    expect(confirmation, findsNothing);
    expect(manual, findsNothing);
    expect(sheet, findsOneWidget);
    expect(await tester.runAsync(deps.expenses.getAll), isEmpty);
    expect(cameras.where((camera) => camera.open), isEmpty);
    expect(folder.listSync(), isEmpty);
    expect(tester.takeException(), isNull);
  }

  bool shutterEnabled(WidgetTester tester) =>
      tester.widget<ShutterButton>(shutter).onPressed != null;

  testWidgets('a corrected receipt reaches the Dashboard and the history', (
    tester,
  ) async {
    final deps = await start(tester);
    expect(cameras, isEmpty);

    await openScan(tester);
    expect(cameras.single.starts, 1);
    await shoot(tester);
    expect(find.text('12,50'), findsOneWidget);

    await tester.enterText(amountInput, '13,20');
    await chooseCoffee(tester);
    await save(tester);

    Finder within(Finder parent, String text) =>
        find.descendant(of: parent, matching: find.text(text));
    expect(within(dashboard, merchant), findsOneWidget);
    // The monthly total and the expense itself.
    expect(within(dashboard, '13,20 €'), findsNWidgets(2));

    await select(tester, AppDestination.expenses);
    await waitFor(tester, find.byType(ExpenseListItem));
    final history = find.byType(ExpenseHistoryScreen);
    expect(within(history, merchant), findsOneWidget);
    expect(within(find.byType(ExpenseListItem), '13,20 €'), findsOneWidget);

    final stored = (await tester.runAsync(deps.expenses.getAll))!.single;
    expect(stored.amountCents, 1320);
    expect(stored.categoryId, 'coffee');
    expect(stored.entryMethod, ExpenseEntryMethod.camera);
    expect(cameras.single.open, isFalse);
    expect(folder.listSync(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new photo uses a new camera and saves once', (tester) async {
    final deps = await start(tester);
    await openScan(tester);
    await shoot(tester);

    recognizer.text = receipt('8,40');
    await retake(tester);
    expect(confirmation, findsNothing);
    expect(scan, findsOneWidget);
    expect(cameras, hasLength(2));
    expect(cameras.first.open, isFalse);
    expect(cameras.last.open, isTrue);

    await shoot(tester);
    expect(find.text('8,40'), findsOneWidget);
    expect(find.text('12,50'), findsNothing);
    await chooseCoffee(tester);
    await save(tester);

    final stored = await tester.runAsync(deps.expenses.getAll);
    expect(stored!.single.amountCents, 840);
    expect(recognizer.calls, 2);
  });

  testWidgets('the confirmation replaces the scan and back shows the menu', (
    tester,
  ) async {
    final deps = await start(tester);
    await openScan(tester);
    await shoot(tester);
    // Also not kept underneath, where back would reveal it locked.
    expect(find.byType(ReceiptScanScreen, skipOffstage: false), findsNothing);

    await tester.enterText(amountInput, '13');
    await goBack(tester);
    await expectMenuAndNothingStored(tester, deps);
  });

  testWidgets('system back from the confirmation shows the menu', (
    tester,
  ) async {
    final deps = await start(tester);
    await openScan(tester);
    await shoot(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await expectMenuAndNothingStored(tester, deps);
  });

  testWidgets('back from the scan shows the menu and it opens again', (
    tester,
  ) async {
    final deps = await start(tester);
    await openScan(tester);
    await goBack(tester);
    await expectMenuAndNothingStored(tester, deps);

    await openScan(tester);
    expect(cameras, hasLength(2));
    expect(shutterEnabled(tester), isTrue);
  });

  testWidgets('a camera failure leads to manual entry', (tester) async {
    cameraFailure = ReceiptCameraFailure.permissionDenied;
    final deps = await start(tester);
    await openScan(tester);
    await tapVisible(tester, find.text('Χειροκίνητη καταχώρηση'));
    expect(manual, findsOneWidget);
    expect(find.byType(ReceiptScanScreen, skipOffstage: false), findsNothing);

    await tester.enterText(amountInput, '5,70');
    await tester.enterText(find.byType(TextField).at(1), 'Καφενείο');
    await tapVisible(tester, find.text('Επιλέξτε ημερομηνία'));
    // Accepts the current day.
    final picker = tester.element(find.byType(DatePickerDialog));
    await tester.tap(find.text(MaterialLocalizations.of(picker).okButtonLabel));
    await tester.pumpAndSettle();
    await chooseCoffee(tester);
    await save(tester);

    final stored = (await tester.runAsync(deps.expenses.getAll))!.single;
    expect(stored.amountCents, 570);
    expect(stored.entryMethod, ExpenseEntryMethod.manual);
  });

  testWidgets('back from that manual entry shows the menu', (tester) async {
    cameraFailure = ReceiptCameraFailure.unavailable;
    final deps = await start(tester);
    await openScan(tester);
    await tapVisible(tester, find.text('Χειροκίνητη καταχώρηση'));
    await tester.enterText(amountInput, '5,70');

    await goBack(tester);
    await expectMenuAndNothingStored(tester, deps);
  });

  testWidgets('a double tap opens one scan', (tester) async {
    await start(tester);
    await tester.tap(photoTile);
    await tester.tap(photoTile, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(cameras, hasLength(1));
    await goBack(tester);
    expect(sheet, findsOneWidget);
  });

  testWidgets('does not open again while the old scan is closing', (
    tester,
  ) async {
    await start(tester);
    await openScan(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(scan, findsOneWidget);
    // The menu already takes taps during the animation.
    await tester.tap(photoTile);
    await tester.pumpAndSettle();
    expect(scan, findsNothing);
    expect(cameras, hasLength(1));

    await openScan(tester);
    expect(shutterEnabled(tester), isTrue);
  });

  testWidgets('a retake waits until the old camera has closed', (tester) async {
    await start(tester);
    await openScan(tester);
    final gate = cameras.single.stopGate = Completer<void>();
    await shoot(tester);
    await retake(tester);

    expect(cameras.last.starts, 0);
    expect(shutterEnabled(tester), isFalse);

    gate.complete();
    await settleRealTime(tester);
    expect(cameras.first.open, isFalse);
    expect(cameras.last.starts, 1);
    expect(shutterEnabled(tester), isTrue);
  });

  testWidgets('a scan left before it opened does not let the next one hurry', (
    tester,
  ) async {
    await start(tester);
    await openScan(tester);
    final gate = cameras.single.stopGate = Completer<void>();
    await goBack(tester);
    await openScan(tester);
    await goBack(tester);
    await openScan(tester);
    expect(cameras, hasLength(3));
    expect(cameras.last.starts, 0);

    gate.complete();
    await tester.pumpAndSettle();
    expect(cameras[1].starts, 0);
    expect(cameras.last.starts, 1);
    expect(shutterEnabled(tester), isTrue);
  });

  testWidgets('a photo running while leaving is deleted before reopening', (
    tester,
  ) async {
    await start(tester);
    await openScan(tester);
    final gate = cameras.single.photoGate = Completer<void>();
    await tester.tap(shutter);
    await tester.pump();
    await goBack(tester);
    await openScan(tester);
    expect(cameras.first.stops, 0);
    expect(cameras.last.starts, 0);

    gate.complete();
    await tester.pumpAndSettle();
    expect(cameras.first.open, isFalse);
    expect(cameras.last.starts, 1);
    expect(recognizer.calls, 0);
    expect(folder.listSync(), isEmpty);
  });
}
