import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notification_channel_config.dart';

/// Minimal inspected state for one Android notification channel reported by
/// `NotificationManagerCompat.getNotificationChannels()`.
final class AndroidChannelInspection {
  /// Creates an inspected channel descriptor.
  const AndroidChannelInspection({required this.id, required this.isBlocked});

  /// Exact Android channel ID.
  final String id;

  /// Whether the user has disabled this channel (`Importance.none` on Android
  /// 8.0+).
  final bool isBlocked;
}

/// Narrow, injectable boundary around Android local-notification platform APIs.
///
/// Ordinary unit tests inject deterministic fakes without invoking Flutter
/// platform channels.
abstract interface class AndroidNotificationPlatform {
  /// Non-prompting initialization configuring [defaultIconResourceName].
  Future<bool?> initialize({required String defaultIconResourceName});

  /// Creates the feature notification channel on Android 8.0+ without deleting
  /// or overriding user-controlled channel settings.
  Future<void> createNotificationChannel(
    ContextualNotificationChannelConfig config,
  );

  /// Non-prompting check matching `NotificationManagerCompat.areNotificationsEnabled()`.
  Future<bool?> areNotificationsEnabled();

  /// Explicit Android 13+ `POST_NOTIFICATIONS` permission prompt (on API
  /// 24–32, returns `areNotificationsEnabled()` without prompting).
  Future<bool?> requestNotificationsPermission();

  /// Non-prompting inspection of OS notification channels.
  ///
  /// Returns `null` if unavailable, an empty list on pre-channel Android
  /// (API 24–25) or if no channels exist, or the list of registered channels
  /// with live user-controlled block status (`Importance.none`).
  Future<List<AndroidChannelInspection>?> getNotificationChannels();

  /// Explicitly opens Android's app notification settings screen (with fallback
  /// to app details). Must be invoked only in response to direct user action.
  Future<bool?> openAppNotificationSettings();

  /// Initiates immediate notification display on Android.
  ///
  /// Implementations MUST invoke the underlying platform `show` method
  /// synchronously before returning the [Future], with zero preceding `await`,
  /// lazy initialization, or permission checks.
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required ContextualNotificationChannelConfig channelConfig,
  });
}

/// Production [AndroidNotificationPlatform] backed by
/// `flutter_local_notifications: 22.3.3` (`AndroidFlutterLocalNotificationsPlugin`).
///
/// Uses non-intrusive `Importance.low`, `Priority.low` (for pre-channel API
/// 24–25), `NotificationVisibility.private`, `autoCancel: true`, empty/null
/// payload, and `AndroidNotificationChannelAction.createIfNotExists` so
/// user-modified channel settings are never overridden.
final class FlutterLocalNotificationsAndroidPlatform
    implements AndroidNotificationPlatform {
  /// Creates a platform adapter with no construction side effects.
  FlutterLocalNotificationsAndroidPlatform({
    FlutterLocalNotificationsPlugin? plugin,
    AndroidFlutterLocalNotificationsPlugin? androidPlugin,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _cachedAndroidPlugin = androidPlugin;

  final FlutterLocalNotificationsPlugin _plugin;
  AndroidFlutterLocalNotificationsPlugin? _cachedAndroidPlugin;

  AndroidFlutterLocalNotificationsPlugin? _resolveAndroidPlugin() {
    return _cachedAndroidPlugin ??= _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
  }

  @override
  Future<bool?> initialize({required String defaultIconResourceName}) async {
    final androidPlugin = _resolveAndroidPlugin();
    if (androidPlugin == null) {
      return null;
    }
    return androidPlugin.initialize(
      settings: AndroidInitializationSettings(defaultIconResourceName),
    );
  }

  @override
  Future<void> createNotificationChannel(
    ContextualNotificationChannelConfig config,
  ) async {
    final androidPlugin = _resolveAndroidPlugin();
    if (androidPlugin == null) {
      throw StateError('Android notification plugin unavailable.');
    }
    final channel = AndroidNotificationChannel(
      config.channelId,
      config.channelName,
      description: config.channelDescription,
      importance: Importance.low,
      playSound: config.playSound,
      enableVibration: config.enableVibration,
      enableLights: config.enableLights,
      showBadge: config.showBadge,
    );
    await androidPlugin.createNotificationChannel(channel);
  }

  @override
  Future<bool?> areNotificationsEnabled() async {
    final androidPlugin = _resolveAndroidPlugin();
    if (androidPlugin == null) {
      return null;
    }
    return androidPlugin.areNotificationsEnabled();
  }

  @override
  Future<bool?> requestNotificationsPermission() async {
    final androidPlugin = _resolveAndroidPlugin();
    if (androidPlugin == null) {
      return null;
    }
    return androidPlugin.requestNotificationsPermission();
  }

  @override
  Future<List<AndroidChannelInspection>?> getNotificationChannels() async {
    final androidPlugin = _resolveAndroidPlugin();
    if (androidPlugin == null) {
      return null;
    }
    final channels = await androidPlugin.getNotificationChannels();
    if (channels == null) {
      return null;
    }
    return List<AndroidChannelInspection>.unmodifiable(
      channels.map(
        (channel) => AndroidChannelInspection(
          id: channel.id,
          isBlocked: channel.importance == Importance.none,
        ),
      ),
    );
  }

  @override
  Future<bool?> openAppNotificationSettings() async {
    final androidPlugin = _resolveAndroidPlugin();
    if (androidPlugin == null) {
      return false;
    }
    return androidPlugin.openAppNotificationSettings();
  }

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required ContextualNotificationChannelConfig channelConfig,
  }) {
    // Synchronous platform-call initiation: no `async` keyword and no `await`
    // before `AndroidFlutterLocalNotificationsPlugin.show(...)`, which directly
    // invokes `_channel.invokeMethod('show', ...)`.
    final androidPlugin = _resolveAndroidPlugin();
    if (androidPlugin == null) {
      throw StateError('Android notification plugin unavailable.');
    }
    final details = AndroidNotificationDetails(
      channelConfig.channelId,
      channelConfig.channelName,
      channelDescription: channelConfig.channelDescription,
      icon: channelConfig.smallIconResourceName,
      importance: Importance.low,
      priority: Priority.low,
      playSound: channelConfig.playSound,
      enableVibration: channelConfig.enableVibration,
      enableLights: channelConfig.enableLights,
      channelShowBadge: channelConfig.showBadge,
      silent: !channelConfig.playSound && !channelConfig.enableVibration,
      visibility: NotificationVisibility.private,
      autoCancel: channelConfig.autoCancel,
      channelAction: AndroidNotificationChannelAction.createIfNotExists,
    );
    return androidPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
      payload: null,
    );
  }
}
