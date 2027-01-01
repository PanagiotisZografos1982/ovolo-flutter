import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_gateway.dart';

void main() {
  Position makePosition({
    double latitude = 37.9800,
    double longitude = 23.7300,
    double accuracy = 10.0,
    bool hasAccuracy = true,
    DateTime? timestamp,
    bool isMocked = false,
  }) => Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: timestamp ?? DateTime.utc(2027, 1, 1, 12, 0, 5),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
    isMocked: isMocked,
    hasAccuracy: hasAccuracy,
  );

  group('construction and delegation', () {
    test('makes no plugin calls on construction and delegates non-prompting checks without calling requestPermission', () async {
      var serviceCalls = 0;
      var checkCalls = 0;
      var requestCalls = 0;
      var accuracyCalls = 0;
      var streamCalls = 0;

      var nextServiceEnabled = true;
      var nextPermission = LocationPermission.denied;
      var nextAccuracy = LocationAccuracyStatus.precise;

      final gateway = GeolocatorMonitoringGateway(
        isLocationServiceEnabled: () async {
          serviceCalls += 1;
          return nextServiceEnabled;
        },
        checkPermission: () async {
          checkCalls += 1;
          return nextPermission;
        },
        requestPermission: () async {
          requestCalls += 1;
          return LocationPermission.whileInUse;
        },
        getLocationAccuracy: () async {
          accuracyCalls += 1;
          return nextAccuracy;
        },
        getPositionStream: ({LocationSettings? locationSettings}) {
          streamCalls += 1;
          return const Stream<Position>.empty();
        },
      );

      // Construction must have zero side effects.
      expect(serviceCalls, 0);
      expect(checkCalls, 0);
      expect(requestCalls, 0);
      expect(accuracyCalls, 0);
      expect(streamCalls, 0);

      // Service enabled and disabled results are preserved.
      for (final expected in [true, false]) {
        nextServiceEnabled = expected;
        expect(await gateway.isLocationServiceEnabled(), expected);
      }
      expect(serviceCalls, 2);

      // Every installed LocationPermission outcome is preserved.
      for (final permission in LocationPermission.values) {
        nextPermission = permission;
        expect(await gateway.checkPermission(), permission);
      }
      expect(checkCalls, LocationPermission.values.length);

      // Every installed LocationAccuracyStatus outcome is preserved.
      for (final status in LocationAccuracyStatus.values) {
        nextAccuracy = status;
        expect(await gateway.getLocationAccuracy(), status);
      }
      expect(accuracyCalls, LocationAccuracyStatus.values.length);

      // Non-prompting checks must never invoke requestPermission or stream creation.
      expect(requestCalls, 0);
      expect(streamCalls, 0);
    });

    test('invokes requestPermission only through explicit requestPermission and preserves all outcomes', () async {
      var requestCalls = 0;
      var nextPermission = LocationPermission.denied;

      final gateway = GeolocatorMonitoringGateway(
        requestPermission: () async {
          requestCalls += 1;
          return nextPermission;
        },
      );

      for (final permission in LocationPermission.values) {
        nextPermission = permission;
        expect(await gateway.requestPermission(), permission);
      }
      expect(requestCalls, LocationPermission.values.length);
    });
  });

  group('Android stream settings and interval validation', () {
    test('constructs Mode L AndroidSettings with approved defaults and valid whole-millisecond intervals', () {
      final captured = <LocationSettings?>[];
      final gateway = GeolocatorMonitoringGateway(
        getPositionStream: ({LocationSettings? locationSettings}) {
          captured.add(locationSettings);
          return const Stream<Position>.empty();
        },
      );

      final validIntervals = <Duration>[
        GeofencePolicy().updateInterval, // 5 seconds
        const Duration(milliseconds: 1),
        const Duration(milliseconds: 2500),
        const Duration(
          milliseconds:
              GeolocatorMonitoringGateway.maxAndroidIntervalMilliseconds,
        ),
      ];

      for (final interval in validIntervals) {
        gateway.watchPositions(interval: interval);
      }

      expect(captured.length, validIntervals.length);
      for (var i = 0; i < validIntervals.length; i++) {
        final settings = captured[i];
        expect(settings, isA<AndroidSettings>());
        final android = settings! as AndroidSettings;
        expect(android.accuracy, LocationAccuracy.high);
        expect(android.distanceFilter, 0);
        expect(android.forceLocationManager, isTrue);
        expect(android.intervalDuration, validIntervals[i]);
        expect(android.timeLimit, isNull);
        expect(android.foregroundNotificationConfig, isNull);

        final json = android.toJson();
        expect(json['forceLocationManager'], isTrue);
        expect(json['distanceFilter'], 0);
        expect(json['timeInterval'], validIntervals[i].inMilliseconds);
        expect(json['foregroundNotificationConfig'], isNull);
      }
    });

    test('rejects zero, negative, fractional-millisecond, and overflowing intervals before calling plugin', () {
      var streamCalls = 0;
      final gateway = GeolocatorMonitoringGateway(
        getPositionStream: ({LocationSettings? locationSettings}) {
          streamCalls += 1;
          return const Stream<Position>.empty();
        },
      );

      final invalidIntervals = <Duration>[
        Duration.zero,
        const Duration(milliseconds: -1),
        const Duration(microseconds: -500),
        const Duration(microseconds: 1),
        const Duration(microseconds: 999),
        const Duration(milliseconds: 5000, microseconds: 1),
        const Duration(
          milliseconds:
              GeolocatorMonitoringGateway.maxAndroidIntervalMilliseconds + 1,
        ),
      ];

      for (final interval in invalidIntervals) {
        expect(
          () => gateway.watchPositions(interval: interval),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'interval')
                .having(
                  (e) => e.toString(),
                  'description',
                  isNot(contains(interval.toString())),
                ),
          ),
        );
      }
      expect(streamCalls, 0);
    });
  });

  group('stream ownership and error propagation', () {
    test('preserves stream ownership without implicit subscription, buffering, replay, or retries', () async {
      var streamCalls = 0;
      var listenCount = 0;
      var cancelCount = 0;

      late StreamController<Position> controller;
      controller = StreamController<Position>(
        onListen: () => listenCount += 1,
        onCancel: () => cancelCount += 1,
      );

      final gateway = GeolocatorMonitoringGateway(
        getPositionStream: ({LocationSettings? locationSettings}) {
          streamCalls += 1;
          return controller.stream;
        },
      );

      final stream = gateway.watchPositions(
        interval: GeofencePolicy().updateInterval,
      );

      // No implicit subscription or extra stream invocation.
      expect(streamCalls, 1);
      expect(listenCount, 0);
      expect(controller.hasListener, isFalse);

      final received = <Position>[];
      final errors = <Object>[];
      final secondReceived = Completer<void>();
      final subscription = stream.listen((position) {
        received.add(position);
        if (received.length == 2 && !secondReceived.isCompleted) {
          secondReceived.complete();
        }
      }, onError: errors.add);

      expect(listenCount, 1);
      expect(controller.hasListener, isTrue);

      final first = makePosition(latitude: 37.9801);
      final second = makePosition(latitude: 37.9802);
      final streamError = const LocationServiceDisabledException();

      controller.add(first);
      controller.addError(streamError);
      controller.add(second);
      await secondReceived.future;

      expect(received.length, 2);
      expect(identical(received[0], first), isTrue);
      expect(identical(received[1], second), isTrue);
      expect(errors, [same(streamError)]);

      // Caller cancellation propagates directly to the underlying subscription.
      await subscription.cancel();
      expect(cancelCount, 1);
      expect(streamCalls, 1);
      await controller.close();

      // Underlying completion propagates cleanly with no hidden buffering or replay.
      final closingController = StreamController<Position>();
      final completingGateway = GeolocatorMonitoringGateway(
        getPositionStream: ({LocationSettings? locationSettings}) =>
            closingController.stream,
      );
      final doneCompleter = Completer<void>();
      final doneSub = completingGateway
          .watchPositions(interval: const Duration(seconds: 5))
          .listen((_) {}, onDone: doneCompleter.complete);
      await closingController.close();
      await doneCompleter.future;
      expect(doneCompleter.isCompleted, isTrue);
      await doneSub.cancel();
    });

    test(
      'propagates status and stream-construction failures without retrying',
      () async {
        var serviceCalls = 0;
        var checkCalls = 0;
        var requestCalls = 0;
        var accuracyCalls = 0;
        var streamCalls = 0;

        final serviceError = StateError('service check failed');
        final checkError = StateError('permission check failed');
        final requestError = const PermissionRequestInProgressException(
          'in progress',
        );
        final accuracyError = const PermissionDeniedException('denied');
        final streamError = const AlreadySubscribedException();

        final gateway = GeolocatorMonitoringGateway(
          isLocationServiceEnabled: () async {
            serviceCalls += 1;
            throw serviceError;
          },
          checkPermission: () async {
            checkCalls += 1;
            throw checkError;
          },
          requestPermission: () async {
            requestCalls += 1;
            throw requestError;
          },
          getLocationAccuracy: () async {
            accuracyCalls += 1;
            throw accuracyError;
          },
          getPositionStream: ({LocationSettings? locationSettings}) {
            streamCalls += 1;
            throw streamError;
          },
        );

        await expectLater(
          gateway.isLocationServiceEnabled(),
          throwsA(same(serviceError)),
        );
        await expectLater(gateway.checkPermission(), throwsA(same(checkError)));
        await expectLater(
          gateway.requestPermission(),
          throwsA(same(requestError)),
        );
        await expectLater(
          gateway.getLocationAccuracy(),
          throwsA(same(accuracyError)),
        );
        expect(
          () => gateway.watchPositions(interval: const Duration(seconds: 5)),
          throwsA(same(streamError)),
        );

        expect(serviceCalls, 1);
        expect(checkCalls, 1);
        expect(requestCalls, 1);
        expect(accuracyCalls, 1);
        expect(streamCalls, 1);
      },
    );
  });
}
