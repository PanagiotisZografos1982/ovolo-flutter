import '../domain/notification_dispatch_outcome.dart';

/// Immutable channel, icon, and notification-ID configuration for Ovolo A7
/// contextual notifications on Android.
///
/// Defaults reflect the approved A7.2 / A7.6 configuration:
/// - Channel ID: `ovolo_contextual_reminders`
/// - Non-intrusive `Importance.low` / `Priority.low`
/// - Sound, vibration, lights, and badges disabled by default
/// - `NotificationVisibility.private` and `autoCancel: true`
/// - Dedicated monochrome drawable `ic_stat_ovolo_reminder`
/// - Proposed non-colliding ID range `77000..77999`
final class ContextualNotificationChannelConfig {
  /// Default approved feature-specific Android notification channel ID.
  static const String defaultChannelId = 'ovolo_contextual_reminders';

  /// Default approved Greek channel name shown in Android notification settings.
  static const String defaultChannelName = 'Ειδοποιήσεις συνειδητών αγορών';

  /// Default approved Greek channel description shown in Android settings.
  static const String defaultChannelDescription =
      'Ήπιες τοπικές υπενθυμίσεις για συνειδητές αγορές όταν χρησιμοποιείς το Ovolo.';

  /// Default monochrome Android drawable resource name retained in release APK.
  static const String defaultSmallIconResourceName = 'ic_stat_ovolo_reminder';

  /// Default inclusive lower bound of A7 notification IDs.
  static const int defaultMinNotificationId = 77000;

  /// Default inclusive upper bound of A7 notification IDs.
  static const int defaultMaxNotificationId = 77999;

  /// Creates a validated Android notification channel configuration.
  ///
  /// Errors name only the invalid parameter without disclosing values.
  ContextualNotificationChannelConfig({
    this.channelId = defaultChannelId,
    this.channelName = defaultChannelName,
    this.channelDescription = defaultChannelDescription,
    this.smallIconResourceName = defaultSmallIconResourceName,
    this.minNotificationId = defaultMinNotificationId,
    this.maxNotificationId = defaultMaxNotificationId,
    this.playSound = false,
    this.enableVibration = false,
    this.enableLights = false,
    this.showBadge = false,
    this.autoCancel = true,
  }) {
    if (channelId.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'channelId');
    }
    if (channelName.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'channelName');
    }
    if (channelDescription.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'channelDescription');
    }
    if (smallIconResourceName.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'smallIconResourceName');
    }
    if (minNotificationId < 1 ||
        minNotificationId >
            NotificationDispatchRecord.maxAndroidNotificationId) {
      throw ArgumentError(
        'Must be a positive 32-bit integer',
        'minNotificationId',
      );
    }
    if (maxNotificationId < minNotificationId ||
        maxNotificationId >
            NotificationDispatchRecord.maxAndroidNotificationId) {
      throw ArgumentError(
        'Must be >= minNotificationId and within signed 32-bit range',
        'maxNotificationId',
      );
    }
  }

  final String channelId;
  final String channelName;
  final String channelDescription;
  final String smallIconResourceName;
  final int minNotificationId;
  final int maxNotificationId;
  final bool playSound;
  final bool enableVibration;
  final bool enableLights;
  final bool showBadge;
  final bool autoCancel;
}

/// Deterministic cyclic allocator for positive Android notification IDs within
/// an approved inclusive range (`77000..77999` by default).
final class NotificationIdAllocator {
  /// Creates an allocator bounded to `[minId, maxId]`.
  NotificationIdAllocator({
    this.minId = ContextualNotificationChannelConfig.defaultMinNotificationId,
    this.maxId = ContextualNotificationChannelConfig.defaultMaxNotificationId,
  }) : _nextId = minId {
    if (minId < 1 ||
        minId > NotificationDispatchRecord.maxAndroidNotificationId) {
      throw ArgumentError('Must be a positive 32-bit integer', 'minId');
    }
    if (maxId < minId ||
        maxId > NotificationDispatchRecord.maxAndroidNotificationId) {
      throw ArgumentError(
        'Must be >= minId and within signed 32-bit range',
        'maxId',
      );
    }
  }

  /// Creates an allocator matching [config]'s validated ID range.
  NotificationIdAllocator.fromConfig(ContextualNotificationChannelConfig config)
    : this(minId: config.minNotificationId, maxId: config.maxNotificationId);

  final int minId;
  final int maxId;
  int _nextId;

  /// Returns the next positive notification ID within `[minId, maxId]`,
  /// wrapping back to [minId] after [maxId].
  int nextId() {
    final allocated = _nextId;
    _nextId = allocated == maxId ? minId : allocated + 1;
    return allocated;
  }
}
