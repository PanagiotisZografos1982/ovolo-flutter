import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/location/location_controller.dart';
import 'package:ovolo/features/location/services/location_service.dart';
import 'package:ovolo/features/place_rules/widgets/location_selection_widget.dart';

void main() {
  const status = 'Κατάσταση δοκιμής';
  const error = 'Μήνυμα σφάλματος δοκιμής';
  const warning = 'Προειδοποίηση δοκιμής';
  const firstRequest = 'Λήψη τρέχουσας τοποθεσίας';
  const newRequest = 'Νέα μέτρηση GPS';
  const select = 'Χρήση αυτής της τοποθεσίας';
  const clear = 'Αφαίρεση επιλογής';

  const selected = 'Έχεις επιλέξει αυτή την τοποθεσία.';
  const notSelected = 'Δεν έχεις επιλέξει ακόμη αυτή την τοποθεσία.';
  const unsuitable = 'Η μέτρηση δεν είναι κατάλληλη για χρήση.';
  final replaced = find.textContaining('δεν ισχύει για τη νέα μέτρηση');
  final unavailable = find.textContaining('δεν μπορεί να χρησιμοποιηθεί τώρα');

  final widget = find.byType(LocationSelectionWidget);
  final progress = find.byType(CircularProgressIndicator);
  final coordinates = find.textContaining('Γεωγραφικό');

  late int requests;
  late int clears;
  late List<LocationFix> selections;

  LocationFix makeFix({
    double? accuracy = 25,
    LocationPrecision precision = LocationPrecision.precise,
    bool mocked = false,
    DateTime? timestamp,
  }) => LocationFix(
    latitude: 12.345678901,
    longitude: -45.678901234,
    accuracyMeters: accuracy,
    timestamp: timestamp ?? DateTime.utc(2026, 12, 31, 12),
    precision: precision,
    isMocked: mocked,
  );

  Widget app(Widget child) => MaterialApp(
    theme: OvoloTheme.light,
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );

  Future<void> useSize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  /// Mounts the widget with every permission and callback unless disabled.
  Future<void> mount(
    WidgetTester tester,
    LocationState state, {
    LocationFix? fix,
    LocationFix? selectedFix,
    String? errorMessage,
    List<String> qualityMessages = const [],
    bool canRequest = true,
    bool canUseFix = true,
    bool hasCallbacks = true,
    Size size = const Size(400, 1000),
  }) async {
    await useSize(tester, size);
    await tester.pumpWidget(
      app(
        LocationSelectionWidget(
          state: state,
          statusText: status,
          fix: fix,
          selectedFix: selectedFix,
          errorMessage: errorMessage,
          qualityMessages: qualityMessages,
          canRequestLocation: canRequest,
          canUseFix: canUseFix,
          onRequestPressed: hasCallbacks ? () => requests++ : null,
          onSelectPressed: hasCallbacks ? selections.add : null,
          onClearSelectionPressed: hasCallbacks ? () => clears++ : null,
        ),
      ),
    );
  }

  /// Checks what assistive technology sees, then taps the button.
  Future<void> tapButton(
    WidgetTester tester,
    String label, {
    required bool isEnabled,
  }) async {
    final button = find.widgetWithText(TextButton, label);
    expect(
      tester.getSemantics(button),
      isSemantics(
        label: label,
        isButton: true,
        isEnabled: isEnabled,
        hasTapAction: isEnabled,
      ),
    );
    await tester.tap(button);
    await tester.pump();
  }

  void expectNoCallbacks() {
    expect((requests, clears), (0, 0));
    expect(selections, isEmpty);
  }

  setUpAll(() async {
    // Real glyph widths are needed to check wrapping and clipping.
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
    await inter.load();
  });

  setUp(() {
    requests = 0;
    clears = 0;
    selections = [];
  });

  testWidgets('idle offers acquisition without showing a location', (
    tester,
  ) async {
    // A fix outside the success state must be ignored.
    await mount(tester, LocationState.idle, fix: makeFix());

    expect(find.text('Τοποθεσία περιοχής'), findsOneWidget);
    expect(find.text(status), findsOneWidget);
    expect(coordinates, findsNothing);
    expect(find.text(notSelected), findsNothing);
    expect(find.text(clear), findsNothing);
    expectNoCallbacks();

    await tapButton(tester, select, isEnabled: false);
    expectNoCallbacks();
    await tapButton(tester, firstRequest, isEnabled: true);
    expect(requests, 1);
    expect(selections, isEmpty);
  });

  testWidgets('loading shows progress and blocks every action', (tester) async {
    final fix = makeFix();
    await mount(
      tester,
      LocationState.loading,
      fix: fix,
      selectedFix: fix,
      qualityMessages: [warning],
      errorMessage: error,
    );

    expect(progress, findsOneWidget);
    expect(find.text(status), findsOneWidget);
    expect(coordinates, findsNothing);
    expect(find.text(warning), findsNothing);
    expect(find.text(error), findsNothing);
    expect(find.text(selected), findsNothing);
    expect(unavailable, findsOneWidget);

    await tapButton(tester, firstRequest, isEnabled: false);
    await tapButton(tester, select, isEnabled: false);
    await tapButton(tester, clear, isEnabled: false);
    expectNoCallbacks();
  });

  testWidgets('success passes the exact fix only when it is selected', (
    tester,
  ) async {
    final fix = makeFix();
    await mount(tester, LocationState.success, fix: fix, errorMessage: error);

    expect(progress, findsNothing);
    expect(find.text(error), findsNothing);
    expect(find.text('Ακρίβεια μέτρησης: περίπου 25 μέτρα'), findsOneWidget);
    expect(find.text('Γεωγραφικό πλάτος: 12,34568'), findsOneWidget);
    expect(find.text('Γεωγραφικό μήκος: -45,67890'), findsOneWidget);
    expect(find.text(notSelected), findsOneWidget);
    expect(find.text(selected), findsNothing);
    expectNoCallbacks();

    await tapButton(tester, select, isEnabled: true);
    expect(selections.single, same(fix));
    expect(fix.latitude, 12.345678901);
    expect(fix.longitude, -45.678901234);

    await tapButton(tester, newRequest, isEnabled: true);
    expect(requests, 1);
    expect(selections, hasLength(1));
  });

  for (final (accuracy, expected) in [
    (null, 'άγνωστη'),
    (0.0, 'άγνωστη'),
    (0.4, 'περίπου 1 μέτρο'),
    (12.0, 'περίπου 12 μέτρα'),
    (50.1, 'περίπου 51 μέτρα'),
  ]) {
    testWidgets('describes an accuracy of $accuracy honestly', (tester) async {
      await mount(
        tester,
        LocationState.success,
        fix: makeFix(accuracy: accuracy),
      );

      expect(find.text('Ακρίβεια μέτρησης: $expected'), findsOneWidget);
    });
  }

  for (final (precision, expected) in [
    (LocationPrecision.precise, 'ακριβής'),
    (LocationPrecision.approximate, 'κατά προσέγγιση'),
    (LocationPrecision.unknown, 'άγνωστος'),
  ]) {
    testWidgets('explains ${precision.name} location access', (tester) async {
      await mount(
        tester,
        LocationState.success,
        fix: makeFix(precision: precision),
      );

      expect(find.text('Τύπος άδειας τοποθεσίας: $expected'), findsOneWidget);
    });
  }

  testWidgets('an unsuitable measurement shows warnings and blocks selection', (
    tester,
  ) async {
    await mount(
      tester,
      LocationState.success,
      fix: makeFix(),
      canUseFix: false,
      qualityMessages: [warning, 'Δεύτερη προειδοποίηση'],
    );

    expect(find.text(status), findsOneWidget);
    expect(find.text(unsuitable), findsOneWidget);
    expect(find.text(warning), findsOneWidget);
    expect(find.text('Δεύτερη προειδοποίηση'), findsOneWidget);
    expect(find.text(notSelected), findsNothing);

    await tapButton(tester, select, isEnabled: false);
    await tapButton(tester, newRequest, isEnabled: true);
    expect(selections, isEmpty);
    expect(requests, 1);
  });

  testWidgets('a mocked measurement keeps its warning when selected', (
    tester,
  ) async {
    const controllerMock = 'Η τοποθεσία έχει επισημανθεί ως προσομοιωμένη.';
    const fallback = 'Η τοποθεσία είναι προσομοιωμένη.';
    final fix = makeFix(mocked: true);

    await mount(
      tester,
      LocationState.success,
      fix: fix,
      qualityMessages: [controllerMock],
    );
    expect(find.text(controllerMock), findsOneWidget);
    expect(find.text(fallback), findsNothing);
    expect(find.text(unsuitable), findsNothing);
    await tapButton(tester, select, isEnabled: true);
    expect(selections.single, same(fix));

    await mount(
      tester,
      LocationState.success,
      fix: fix,
      selectedFix: fix,
      qualityMessages: [controllerMock],
    );
    expect(find.text(controllerMock), findsOneWidget);
    expect(find.text(selected), findsOneWidget);

    await mount(tester, LocationState.success, fix: fix, selectedFix: fix);
    expect(find.text(fallback), findsOneWidget);
  });

  testWidgets('a selected measurement cannot be selected again', (
    tester,
  ) async {
    final fix = makeFix();
    await mount(tester, LocationState.success, fix: fix, selectedFix: fix);

    expect(find.text(selected), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(find.text(notSelected), findsNothing);

    await tapButton(tester, select, isEnabled: false);
    expectNoCallbacks();
    await tapButton(tester, clear, isEnabled: true);
    expect(clears, 1);
    expect((requests, selections.length), (0, 0));
  });

  testWidgets('a new measurement must be selected again', (tester) async {
    final current = makeFix();
    await mount(
      tester,
      LocationState.success,
      fix: current,
      selectedFix: makeFix(),
    );

    // The fixes have equal values, so only their identity differs.
    expect(replaced, findsOneWidget);
    expect(find.text(selected), findsNothing);
    expectNoCallbacks();

    await tapButton(tester, select, isEnabled: true);
    expect(selections.single, same(current));
  });

  testWidgets('a selection that became unusable is not shown as valid', (
    tester,
  ) async {
    final fix = makeFix();
    await mount(
      tester,
      LocationState.success,
      fix: fix,
      selectedFix: fix,
      canUseFix: false,
      qualityMessages: [warning],
    );

    expect(find.text(selected), findsNothing);
    expect(unavailable, findsOneWidget);
    expect(find.text(warning), findsOneWidget);
    await tapButton(tester, select, isEnabled: false);
    await tapButton(tester, newRequest, isEnabled: true);
    await tapButton(tester, clear, isEnabled: true);
    expect((requests, clears, selections.length), (1, 1, 0));
  });

  testWidgets('failure shows the error and permits a retry', (tester) async {
    await mount(
      tester,
      LocationState.failure,
      fix: makeFix(),
      errorMessage: error,
      qualityMessages: [warning],
    );

    expect(find.text(status), findsOneWidget);
    expect(find.text(error), findsOneWidget);
    expect(find.text(warning), findsNothing);
    expect(coordinates, findsNothing);

    await tapButton(tester, select, isEnabled: false);
    await tapButton(tester, newRequest, isEnabled: true);
    expect((requests, selections.length), (1, 0));
  });

  testWidgets('disables actions without callbacks or permission', (
    tester,
  ) async {
    await mount(
      tester,
      LocationState.success,
      fix: makeFix(),
      selectedFix: makeFix(),
      hasCallbacks: false,
    );
    for (final label in [newRequest, select, clear]) {
      await tapButton(tester, label, isEnabled: false);
    }

    await mount(tester, LocationState.idle, canRequest: false);
    await tapButton(tester, firstRequest, isEnabled: false);

    // Success without a measurement is inconsistent, so nothing is selectable.
    await mount(tester, LocationState.success);
    await tapButton(tester, select, isEnabled: false);
    expectNoCallbacks();
  });

  testWidgets('follows a real controller without replacing the selection', (
    tester,
  ) async {
    await useSize(tester, const Size(400, 1000));
    var now = DateTime.utc(2026, 12, 31, 12);
    var fail = false;
    final controller = LocationController(
      readLocation: () async => fail
          ? const LocationReadFailure(LocationFailureReason.timeout)
          : LocationReadSuccess(makeFix(timestamp: now)),
      now: () => now,
    );
    addTearDown(controller.dispose);
    LocationFix? selectedFix;
    late StateSetter rebuild;

    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return ListenableBuilder(
              listenable: controller,
              builder: (context, _) => LocationSelectionWidget(
                state: controller.state,
                statusText: controller.statusText,
                fix: controller.fix,
                selectedFix: selectedFix,
                errorMessage: controller.errorMessage,
                qualityMessages: controller.qualityMessages,
                canRequestLocation: controller.canRequestLocation,
                canUseFix: controller.canUseFix,
                onRequestPressed: controller.requestLocation,
                onSelectPressed: (fix) => setState(() => selectedFix = fix),
              ),
            );
          },
        ),
      ),
    );

    await tapButton(tester, firstRequest, isEnabled: true);
    await tester.pump();
    final first = controller.fix;
    expect(selectedFix, isNull);

    await tapButton(tester, select, isEnabled: true);
    expect(selectedFix, same(first));
    expect(find.text(selected), findsOneWidget);

    now = now.add(const Duration(seconds: 61));
    rebuild(() {});
    await tester.pump();
    expect(find.text(selected), findsNothing);
    expect(find.textContaining('Η μέτρηση είναι παλιά'), findsOneWidget);

    await tapButton(tester, newRequest, isEnabled: true);
    await tester.pump();
    expect(controller.fix, isNot(same(first)));
    expect(selectedFix, same(first));
    expect(replaced, findsOneWidget);
    expect(find.textContaining('Η μέτρηση είναι παλιά'), findsNothing);

    fail = true;
    await tapButton(tester, newRequest, isEnabled: true);
    await tester.pump();
    expect(find.text(controller.errorMessage!), findsOneWidget);
    expect(coordinates, findsNothing);
    expect(replaced, findsNothing);
    expect(unavailable, findsOneWidget);
  });

  for (final (width, scale) in [(280.0, 1.0), (280.0, 2.0), (320.0, 3.0)]) {
    testWidgets('fits a width of $width with text scaled to $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      for (final state in LocationState.values) {
        await mount(
          tester,
          state,
          fix: makeFix(),
          selectedFix: makeFix(),
          errorMessage: error,
          qualityMessages: [warning],
          size: Size(width, 4000),
        );

        expect(tester.takeException(), isNull);
        final texts = find.descendant(
          of: find.descendant(of: widget, matching: find.byType(Text)),
          matching: find.byType(RichText),
        );
        expect(texts, findsAtLeast(5));
        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          texts,
        )) {
          final text = paragraph.text.toPlainText();
          expect(paragraph.textScaler.scale(10), 10 * scale, reason: text);
          expect(
            paragraph.size.height,
            greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.01,
            ),
            reason: '"$text" is clipped',
          );
        }
      }
    });
  }

  testWidgets('announces each group of information once', (tester) async {
    const controllerMock = 'Η τοποθεσία έχει επισημανθεί ως προσομοιωμένη.';
    final fix = makeFix(mocked: true);
    await mount(
      tester,
      LocationState.success,
      fix: fix,
      selectedFix: fix,
      qualityMessages: [controllerMock],
    );

    expect(
      tester.getSemantics(find.text('Τοποθεσία περιοχής')),
      isSemantics(label: 'Τοποθεσία περιοχής', isHeader: true),
    );
    expect(
      tester.getSemantics(find.text(status)),
      isSemantics(
        label: '$status\n$controllerMock\n$selected',
        isLiveRegion: true,
      ),
    );
    expect(
      tester.getSemantics(coordinates.first),
      isSemantics(
        label:
            'Ακρίβεια μέτρησης: περίπου 25 μέτρα\n'
            'Τύπος άδειας τοποθεσίας: ακριβής\n'
            'Γεωγραφικό πλάτος: 12,34568\n'
            'Γεωγραφικό μήκος: -45,67890',
        isLiveRegion: false,
      ),
    );

    await mount(tester, LocationState.loading);
    expect(
      tester.getSemantics(find.text(status)),
      isSemantics(label: status, isLiveRegion: true),
    );
  });

  for (final state in LocationState.values) {
    testWidgets('${state.name} meets contrast and tap target guidelines', (
      tester,
    ) async {
      await mount(
        tester,
        state,
        fix: makeFix(),
        selectedFix: makeFix(),
        canUseFix: false,
        errorMessage: error,
      );

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    });
  }

  testWidgets(
    'shows mocked fallback alongside unrelated warnings and avoids duplicates',
    (tester) async {
      const controllerMock = 'Η τοποθεσία έχει επισημανθεί ως προσομοιωμένη.';
      const fallback = 'Η τοποθεσία είναι προσομοιωμένη.';

      // 1. Mocked fix with no supplied quality messages shows fallback.
      await mount(tester, LocationState.success, fix: makeFix(mocked: true));
      expect(find.text(fallback), findsOneWidget);

      // 2. Mocked fix with unrelated quality message STILL shows fallback.
      await mount(
        tester,
        LocationState.success,
        fix: makeFix(mocked: true),
        qualityMessages: [warning],
      );
      expect(find.text(warning), findsOneWidget);
      expect(find.text(fallback), findsOneWidget);

      // 3. Mocked fix with controller-supplied mock warning shows no duplicate.
      await mount(
        tester,
        LocationState.success,
        fix: makeFix(mocked: true),
        qualityMessages: [warning, controllerMock],
      );
      expect(find.text(warning), findsOneWidget);
      expect(find.text(controllerMock), findsOneWidget);
      expect(find.text(fallback), findsNothing);

      // 4. Non-mocked fix never shows a mocked warning.
      await mount(
        tester,
        LocationState.success,
        fix: makeFix(mocked: false),
        qualityMessages: [warning],
      );
      expect(find.text(warning), findsOneWidget);
      expect(find.text(fallback), findsNothing);
      expect(find.text(controllerMock), findsNothing);
    },
  );
}
