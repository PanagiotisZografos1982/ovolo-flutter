import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/contextual_notifications/contextual_notifications_controller.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_eligibility_engine.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_gateway.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_platform.dart';
import 'package:ovolo/features/contextual_notifications/services/notification_channel_config.dart';
import 'package:ovolo/features/contextual_notifications/widgets/contextual_notifications_control.dart';
import 'package:ovolo/features/geofencing/monitoring/location_permission_lease.dart';

final class _WidgetFakePlatform implements AndroidNotificationPlatform {
  bool? notificationsEnabled = true;
  bool? permissionRequestResult = true;
  int openSettingsCalls = 0;
  List<AndroidChannelInspection>? channels = const [
    AndroidChannelInspection(
      id: ContextualNotificationChannelConfig.defaultChannelId,
      isBlocked: false,
    ),
  ];

  @override
  Future<bool?> initialize({required String defaultIconResourceName}) async =>
      true;

  @override
  Future<void> createNotificationChannel(
    ContextualNotificationChannelConfig config,
  ) async {}

  @override
  Future<bool?> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool?> requestNotificationsPermission() async =>
      permissionRequestResult;

  @override
  Future<List<AndroidChannelInspection>?> getNotificationChannels() async =>
      channels;

  @override
  Future<bool?> openAppNotificationSettings() async {
    openSettingsCalls += 1;
    return true;
  }

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required ContextualNotificationChannelConfig channelConfig,
  }) async {}
}

void main() {
  Widget buildTestApp({
    required ContextualNotificationsController controller,
    double width = 360,
    double textScale = 1.0,
  }) {
    return MaterialApp(
      theme: OvoloTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: width - 24,
              child: ContextualNotificationsControl(controller: controller),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('supports explicit enable, disable, denied/blocked settings flow, and privacy disclosure', (
    tester,
  ) async {
    final platform = _WidgetFakePlatform();
    final gateway = AndroidNotificationGateway(
      platform: platform,
      isAndroidSupported: () => true,
      permissionLease: LocationPermissionLease(),
    );
    final controller = ContextualNotificationsController(
      gateway: gateway,
      eligibilityEngine: NotificationEligibilityEngine(),
    );
    addTearDown(() async {
      await controller.shutdown();
      controller.dispose();
      gateway.dispose();
    });

    await tester.pumpWidget(buildTestApp(controller: controller));

    expect(find.text('Ειδοποιήσεις συνειδητών αγορών'), findsOneWidget);
    expect(
      find.text('Οι ειδοποιήσεις συνειδητών αγορών είναι απενεργοποιημένες.'),
      findsOneWidget,
    );
    expect(find.text('Ενεργοποίηση ειδοποιήσεων'), findsOneWidget);
    expect(find.text('Απενεργοποίηση ειδοποιήσεων'), findsNothing);
    expect(find.text('Άνοιγμα ρυθμίσεων'), findsNothing);
    expect(find.textContaining('χωρίς σύνδεση στο διαδίκτυο'), findsOneWidget);
    expect(find.textContaining('στο προσκήνιο'), findsOneWidget);

    // Explicit enable -> ready
    await tester.tap(find.byKey(const ValueKey('contextual_notifications_enable')));
    await tester.pumpAndSettle();

    expect(find.text('Οι ειδοποιήσεις είναι ενεργές.'), findsOneWidget);
    expect(find.text('Απενεργοποίηση ειδοποιήσεων'), findsOneWidget);
    expect(find.text('Ενεργοποίηση ειδοποιήσεων'), findsNothing);

    // Explicit disable -> disabled
    await tester.tap(
      find.byKey(const ValueKey('contextual_notifications_disable')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Οι ειδοποιήσεις συνειδητών αγορών είναι απενεργοποιημένες.'),
      findsOneWidget,
    );

    // Explicit enable when denied -> shows Άνοιγμα ρυθμίσεων
    platform
      ..notificationsEnabled = false
      ..permissionRequestResult = false;
    await tester.tap(find.byKey(const ValueKey('contextual_notifications_enable')));
    await tester.pumpAndSettle();

    expect(find.text('Δεν έχει δοθεί άδεια ειδοποιήσεων.'), findsOneWidget);
    expect(find.text('Άνοιγμα ρυθμίσεων'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('contextual_notifications_settings')),
    );
    await tester.pumpAndSettle();
    expect(platform.openSettingsCalls, 1);
  });

  testWidgets('meets accessibility semantics, 48dp touch targets, and wraps cleanly on narrow screens at 2.0x and 3.0x text scale', (
    tester,
  ) async {
    final platform = _WidgetFakePlatform()
      ..notificationsEnabled = false
      ..permissionRequestResult = false;
    final gateway = AndroidNotificationGateway(
      platform: platform,
      isAndroidSupported: () => true,
      permissionLease: LocationPermissionLease(),
    );
    final controller = ContextualNotificationsController(
      gateway: gateway,
      eligibilityEngine: NotificationEligibilityEngine(),
    );
    addTearDown(() async {
      await controller.shutdown();
      controller.dispose();
      gateway.dispose();
    });

    await controller.enable();

    for (final (width, scale) in [
      (280.0, 1.0),
      (280.0, 2.0),
      (320.0, 2.0),
      (320.0, 3.0),
    ]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final semanticsHandle = tester.ensureSemantics();
      await tester.pumpWidget(
        buildTestApp(controller: controller, width: width, textScale: scale),
      );
      await tester.pumpAndSettle();

      // Zero layout overflow or rendering exceptions
      expect(tester.takeException(), isNull);

      // Verify every visible action button meets >= 48dp minimum touch target
      for (final keyName in [
        'contextual_notifications_enable',
        'contextual_notifications_disable',
        'contextual_notifications_settings',
      ]) {
        final finder = find.byKey(ValueKey(keyName));
        if (finder.evaluate().isNotEmpty) {
          final size = tester.getSize(finder);
          expect(
            size.height,
            greaterThanOrEqualTo(48.0),
            reason: '$keyName height at width=$width scale=$scale',
          );
          expect(
            size.width,
            greaterThanOrEqualTo(48.0),
            reason: '$keyName width at width=$width scale=$scale',
          );
        }
      }

      // Verify heading and live-region semantics exist
      final headerNode = tester.getSemantics(
        find.text('Ειδοποιήσεις συνειδητών αγορών'),
      );
      expect(headerNode.flagsCollection.isHeader, isTrue);

      final statusNode = tester.getSemantics(
        find.text('Δεν έχει δοθεί άδεια ειδοποιήσεων.'),
      );
      expect(statusNode.flagsCollection.isLiveRegion, isTrue);

      semanticsHandle.dispose();
    }
  });
}
