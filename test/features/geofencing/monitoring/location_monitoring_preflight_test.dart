import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_gateway.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_preflight.dart';

void main() {
  group('platform and construction', () {
    test('makes no gateway or lease calls on construction and starts idle', () {
      final gateway = _FakeMonitoringGateway();
      var leaseCalls = 0;
      var platformCalls = 0;

      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () {
          platformCalls += 1;
          return true;
        },
        tryAcquirePermissionRequest: () {
          leaseCalls += 1;
          return () {};
        },
      );

      expect(preflight.isBusy, isFalse);
      expect(platformCalls, 0);
      expect(leaseCalls, 0);
      expect(gateway.totalCalls, 0);
      expect(gateway.watchCalls, 0);
    });

    test('returns unsupportedPlatform on non-Android platforms without calling gateway or lease', () async {
      final gateway = _FakeMonitoringGateway();
      var leaseCalls = 0;

      final injectedUnsupported = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => false,
        tryAcquirePermissionRequest: () {
          leaseCalls += 1;
          return () {};
        },
      );

      expect(
        await injectedUnsupported.check(canContinue: () => true),
        LocationPreflightOutcome.unsupportedPlatform,
      );
      expect(
        await injectedUnsupported.requestForExplicitStart(
          canContinue: () => true,
        ),
        LocationPreflightOutcome.unsupportedPlatform,
      );
      expect(gateway.totalCalls, 0);
      expect(gateway.watchCalls, 0);
      expect(leaseCalls, 0);

      // Verify default runtime platform predicate rejects iOS and accepts Android.
      final defaultPlatformPreflight = LocationMonitoringPreflight(
        gateway: gateway,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        expect(
          await defaultPlatformPreflight.check(canContinue: () => true),
          LocationPreflightOutcome.unsupportedPlatform,
        );
        expect(gateway.totalCalls, 0);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        expect(
          await defaultPlatformPreflight.check(canContinue: () => true),
          LocationPreflightOutcome.ready,
        );
        expect(gateway.serviceCalls, 1);
        expect(gateway.watchCalls, 0);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('non-prompting check sequence', () {
    test('executes service -> permission -> precision in order, maps every outcome, and never prompts or acquires a lease', () async {
      final gateway = _FakeMonitoringGateway();
      var leaseCalls = 0;
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () {
          leaseCalls += 1;
          return () {};
        },
      );

      // 1. Service disabled short-circuits before permission or accuracy.
      gateway
        ..log.clear()
        ..serviceEnabled = false;
      expect(
        await preflight.check(canContinue: () => true),
        LocationPreflightOutcome.serviceDisabled,
      );
      expect(gateway.log, ['service']);

      // 2. Ungranted permissions never call getLocationAccuracy.
      gateway.serviceEnabled = true;
      for (final (permission, expected) in [
        (LocationPermission.denied, LocationPreflightOutcome.permissionDenied),
        (
          LocationPermission.deniedForever,
          LocationPreflightOutcome.permissionDeniedForever,
        ),
        (
          LocationPermission.unableToDetermine,
          LocationPreflightOutcome.permissionUnavailable,
        ),
      ]) {
        gateway
          ..log.clear()
          ..permission = permission;
        expect(await preflight.check(canContinue: () => true), expected);
        expect(gateway.log, ['service', 'checkPermission']);
      }
      expect(gateway.accuracyCalls, 0);

      // 3. Granted permissions (whileInUse & always) proceed to precision check.
      for (final granted in [
        LocationPermission.whileInUse,
        LocationPermission.always,
      ]) {
        for (final (status, expected) in [
          (LocationAccuracyStatus.precise, LocationPreflightOutcome.ready),
          (
            LocationAccuracyStatus.reduced,
            LocationPreflightOutcome.approximatePrecision,
          ),
          (
            LocationAccuracyStatus.unknown,
            LocationPreflightOutcome.unknownPrecision,
          ),
        ]) {
          gateway
            ..log.clear()
            ..permission = granted
            ..accuracyStatus = status;
          expect(await preflight.check(canContinue: () => true), expected);
          expect(gateway.log, [
            'service',
            'checkPermission',
            'getLocationAccuracy',
          ]);
        }
      }

      expect(gateway.requestCalls, 0);
      expect(gateway.watchCalls, 0);
      expect(leaseCalls, 0);
    });
  });

  group('explicit start permission flow', () {
    test('does not prompt or acquire a lease when permission is already granted, deniedForever, unableToDetermine, or imprecise', () async {
      final gateway = _FakeMonitoringGateway();
      final lease = _FakePermissionLease();
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      for (final (permission, status, expected) in [
        (
          LocationPermission.whileInUse,
          LocationAccuracyStatus.precise,
          LocationPreflightOutcome.ready,
        ),
        (
          LocationPermission.always,
          LocationAccuracyStatus.precise,
          LocationPreflightOutcome.ready,
        ),
        (
          LocationPermission.whileInUse,
          LocationAccuracyStatus.reduced,
          LocationPreflightOutcome.approximatePrecision,
        ),
        (
          LocationPermission.whileInUse,
          LocationAccuracyStatus.unknown,
          LocationPreflightOutcome.unknownPrecision,
        ),
        (
          LocationPermission.deniedForever,
          LocationAccuracyStatus.precise,
          LocationPreflightOutcome.permissionDeniedForever,
        ),
        (
          LocationPermission.unableToDetermine,
          LocationAccuracyStatus.precise,
          LocationPreflightOutcome.permissionUnavailable,
        ),
      ]) {
        gateway
          ..permission = permission
          ..accuracyStatus = status;
        expect(
          await preflight.requestForExplicitStart(canContinue: () => true),
          expected,
        );
      }

      expect(lease.acquireAttempts, 0);
      expect(gateway.requestCalls, 0);
      expect(gateway.watchCalls, 0);
    });

    test('blocks prompting when lease provider is missing or unavailable, and handles non-granted prompt outcomes', () async {
      final gateway = _FakeMonitoringGateway()
        ..permission = LocationPermission.denied;

      // Missing lease provider fails closed.
      final withoutLease = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      );
      expect(
        await withoutLease.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.permissionRequestBlocked,
      );
      expect(gateway.requestCalls, 0);

      // Unavailable lease fails closed.
      final unavailableLease = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () => null,
      );
      expect(
        await unavailableLease.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.permissionRequestBlocked,
      );
      expect(gateway.requestCalls, 0);

      // Non-granted prompt responses return matching typed outcomes without getLocationAccuracy.
      final lease = _FakePermissionLease();
      final withLease = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );
      for (final (promptResult, expected) in [
        (LocationPermission.denied, LocationPreflightOutcome.permissionDenied),
        (
          LocationPermission.deniedForever,
          LocationPreflightOutcome.permissionDeniedForever,
        ),
        (
          LocationPermission.unableToDetermine,
          LocationPreflightOutcome.permissionUnavailable,
        ),
      ]) {
        gateway
          ..permission = LocationPermission.denied
          ..requestResult = promptResult;
        expect(
          await withLease.requestForExplicitStart(canContinue: () => true),
          expected,
        );
      }
      expect(gateway.requestCalls, 3);
      expect(gateway.accuracyCalls, 0);
      expect(lease.releaseCount, 3);
      expect(lease.isHeld, isFalse);
    });

    test('re-runs fresh service, permission, and precision checks after granted prompt without ever prompting twice', () async {
      final lease = _FakePermissionLease();
      final gateway = _FakeMonitoringGateway();
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      // 1. Prompt grants whileInUse -> fresh service, permission, and precision -> ready.
      gateway
        ..log.clear()
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ]
        ..requestResult = LocationPermission.whileInUse
        ..accuracyStatus = LocationAccuracyStatus.precise;

      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.ready,
      );
      expect(gateway.log, [
        'service',
        'checkPermission',
        'requestPermission',
        'service',
        'checkPermission',
        'getLocationAccuracy',
      ]);

      // 2. Prompt grants always -> fresh checks -> ready.
      gateway
        ..log.clear()
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.always,
        ]
        ..requestResult = LocationPermission.always
        ..accuracyStatus = LocationAccuracyStatus.precise;
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.ready,
      );

      // 3. Service disabled after prompt -> serviceDisabled.
      gateway
        ..log.clear()
        ..serviceSequence = [true, false]
        ..permissionSequence = [LocationPermission.denied]
        ..requestResult = LocationPermission.whileInUse;
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.serviceDisabled,
      );

      // 4. Permission revoked after prompt -> permissionDenied with NO second prompt.
      final requestsBefore = gateway.requestCalls;
      gateway
        ..log.clear()
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.denied,
        ]
        ..requestResult = LocationPermission.whileInUse;
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.permissionDenied,
      );
      expect(gateway.requestCalls, requestsBefore + 1);

      // 5. Approximate precision after prompt -> approximatePrecision with NO second prompt.
      gateway
        ..log.clear()
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ]
        ..requestResult = LocationPermission.whileInUse
        ..accuracyStatus = LocationAccuracyStatus.reduced;
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.approximatePrecision,
      );
      expect(gateway.requestCalls, requestsBefore + 2);
      expect(gateway.watchCalls, 0);
    });
  });

  group('permission lease ownership', () {
    test('acquires before prompt, releases once on completion/failure/pre-prompt interruption, and keeps lease held across outstanding prompt despite caller cancellation', () async {
      final trace = <String>[];
      final lease = _FakePermissionLease(onEvent: trace.add);
      final gateway = _FakeMonitoringGateway(onEvent: trace.add);
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      // 1. Acquire precedes prompt, release follows prompt settlement.
      gateway
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ]
        ..requestResult = LocationPermission.whileInUse
        ..accuracyStatus = LocationAccuracyStatus.precise;
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.ready,
      );
      expect(
        trace.indexOf('lease:acquire'),
        lessThan(trace.indexOf('requestPermission')),
      );
      expect(
        trace.indexOf('requestPermission'),
        lessThan(trace.indexOf('lease:release')),
      );
      expect(lease.releaseCount, 1);

      // 2. Released once on thrown requestPermission failure.
      gateway
        ..serviceSequence = [true]
        ..permissionSequence = [LocationPermission.denied]
        ..requestError = const PermissionRequestInProgressException('busy');
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.failure,
      );
      gateway.requestError = null;
      expect(lease.releaseCount, 2);
      expect(lease.isHeld, isFalse);

      // 3. Released without calling requestPermission if eligibility is lost right after acquire.
      var eligible = true;
      final requestsBefore = gateway.requestCalls;
      final prePromptPreflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () {
          final release = lease.tryAcquire();
          eligible = false;
          return release;
        },
      );
      gateway
        ..serviceSequence = [true]
        ..permissionSequence = [LocationPermission.denied];
      expect(
        await prePromptPreflight.requestForExplicitStart(
          canContinue: () => eligible,
        ),
        LocationPreflightOutcome.interrupted,
      );
      expect(gateway.requestCalls, requestsBefore);
      expect(lease.releaseCount, 3);
      expect(lease.isHeld, isFalse);

      // 4. Lease remains held while native prompt Future is outstanding even after caller cancels.
      final promptCompleter = Completer<LocationPermission>();
      final promptEntered = Completer<void>();
      eligible = true;
      gateway
        ..log.clear()
        ..serviceSequence = [true]
        ..permissionSequence = [LocationPermission.denied]
        ..requestCompleter = promptCompleter
        ..onRequestEntered = promptEntered;

      final pending = preflight.requestForExplicitStart(
        canContinue: () => eligible,
      );
      await promptEntered.future;
      expect(lease.isHeld, isTrue);
      expect(lease.releaseCount, 3);

      // Caller becomes ineligible while prompt is still open: lease MUST NOT release early!
      eligible = false;
      await Future<void>.microtask(() {});
      expect(lease.isHeld, isTrue);
      expect(lease.releaseCount, 3);

      promptCompleter.complete(LocationPermission.whileInUse);
      expect(await pending, LocationPreflightOutcome.interrupted);
      expect(lease.isHeld, isFalse);
      expect(lease.releaseCount, 4);
      // No follow-up checks after interrupted prompt.
      expect(gateway.log, ['service', 'checkPermission', 'requestPermission']);
    });

    test('prevents two preflight instances sharing a lease from overlapping prompts without releasing the active lease', () async {
      final sharedLease = _FakePermissionLease();
      final promptCompleter = Completer<LocationPermission>();
      final promptEntered = Completer<void>();

      final gatewayA = _FakeMonitoringGateway()
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ]
        ..requestCompleter = promptCompleter
        ..onRequestEntered = promptEntered;
      final gatewayB = _FakeMonitoringGateway()
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ]
        ..requestResult = LocationPermission.whileInUse;

      final preflightA = LocationMonitoringPreflight(
        gateway: gatewayA,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: sharedLease.tryAcquire,
      );
      final preflightB = LocationMonitoringPreflight(
        gateway: gatewayB,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: sharedLease.tryAcquire,
      );

      final futureA = preflightA.requestForExplicitStart(
        canContinue: () => true,
      );
      await promptEntered.future;
      expect(sharedLease.isHeld, isTrue);

      // Second instance is blocked and must NOT release A's lease.
      expect(
        await preflightB.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.permissionRequestBlocked,
      );
      expect(gatewayB.requestCalls, 0);
      expect(sharedLease.isHeld, isTrue);
      expect(sharedLease.releaseCount, 0);

      promptCompleter.complete(LocationPermission.whileInUse);
      expect(await futureA, LocationPreflightOutcome.ready);
      expect(sharedLease.isHeld, isFalse);
      expect(sharedLease.releaseCount, 1);

      // Once A finishes, B can acquire the shared lease cleanly.
      gatewayB
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ];
      expect(
        await preflightB.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.ready,
      );
      expect(gatewayB.requestCalls, 1);
      expect(sharedLease.releaseCount, 2);
    });
  });

  group('asynchronous caller eligibility and generation safety', () {
    test('interrupts cleanly before gateway work and after every pending step, allowing later independent checks to succeed', () async {
      final gateway = _FakeMonitoringGateway();
      final lease = _FakePermissionLease();
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      // 1. Initially ineligible -> zero gateway calls.
      expect(
        await preflight.check(canContinue: () => false),
        LocationPreflightOutcome.interrupted,
      );
      expect(gateway.totalCalls, 0);

      // 2. Eligibility lost while service check is pending.
      var eligible = true;
      final serviceGate = Completer<bool>();
      gateway
        ..log.clear()
        ..serviceCompleter = serviceGate;
      final fService = preflight.check(canContinue: () => eligible);
      eligible = false;
      serviceGate.complete(true);
      expect(await fService, LocationPreflightOutcome.interrupted);
      expect(gateway.log, ['service']);

      // 3. Eligibility lost while checkPermission is pending.
      eligible = true;
      final permGate = Completer<LocationPermission>();
      final permEntered = Completer<void>();
      gateway
        ..log.clear()
        ..serviceCompleter = null
        ..permissionCompleter = permGate
        ..onPermissionEntered = permEntered;
      final fPerm = preflight.check(canContinue: () => eligible);
      await permEntered.future;
      eligible = false;
      permGate.complete(LocationPermission.whileInUse);
      expect(await fPerm, LocationPreflightOutcome.interrupted);
      expect(gateway.log, ['service', 'checkPermission']);

      // 4. Eligibility lost while getLocationAccuracy is pending.
      eligible = true;
      final accGate = Completer<LocationAccuracyStatus>();
      final accEntered = Completer<void>();
      gateway
        ..log.clear()
        ..permissionCompleter = null
        ..onPermissionEntered = null
        ..permission = LocationPermission.whileInUse
        ..accuracyCompleter = accGate
        ..onAccuracyEntered = accEntered;
      final fAcc = preflight.check(canContinue: () => eligible);
      await accEntered.future;
      eligible = false;
      accGate.complete(LocationAccuracyStatus.precise);
      expect(await fAcc, LocationPreflightOutcome.interrupted);
      expect(gateway.log, [
        'service',
        'checkPermission',
        'getLocationAccuracy',
      ]);

      // 5. Later independent non-prompting check succeeds cleanly.
      gateway
        ..accuracyCompleter = null
        ..onAccuracyEntered = null
        ..accuracyStatus = LocationAccuracyStatus.precise;
      expect(
        await preflight.check(canContinue: () => true),
        LocationPreflightOutcome.ready,
      );
    });

    test('prevents an obsolete replaced request from becoming ready with a generation-aware predicate', () async {
      final lease = _FakePermissionLease();
      final promptGate = Completer<LocationPermission>();
      final promptEntered = Completer<void>();
      final gateway = _FakeMonitoringGateway()
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ]
        ..requestCompleter = promptGate
        ..onRequestEntered = promptEntered;

      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      var currentGeneration = 1;
      var isResumed = true;
      final generation1 = currentGeneration;

      final obsoleteFuture = preflight.requestForExplicitStart(
        canContinue: () => isResumed && currentGeneration == generation1,
      );
      await promptEntered.future;

      // Dialog briefly pauses app, caller replaces request with generation 2,
      // and app resumes again before generation 1's Future resolves.
      isResumed = false;
      currentGeneration = 2;
      isResumed = true;

      promptGate.complete(LocationPermission.whileInUse);
      expect(await obsoleteFuture, LocationPreflightOutcome.interrupted);

      // Fresh generation 2 non-prompting check succeeds.
      final generation2 = currentGeneration;
      gateway
        ..requestCompleter = null
        ..serviceSequence = [true]
        ..permissionSequence = [LocationPermission.whileInUse]
        ..accuracyStatus = LocationAccuracyStatus.precise;
      expect(
        await preflight.check(
          canContinue: () => isResumed && currentGeneration == generation2,
        ),
        LocationPreflightOutcome.ready,
      );
    });

    test('preserves eligibility invariants across all async helper and continuation boundaries without ineligible gateway or lease calls', () async {
      var eligible = true;
      final ineligibleCalls = <String>[];
      final lease = _FakePermissionLease(
        onEvent: (event) {
          if (event == 'lease:acquire' && !eligible) {
            ineligibleCalls.add(event);
          }
        },
      );
      final gateway = _FakeMonitoringGateway(
        onEvent: (event) {
          if (!eligible) {
            ineligibleCalls.add(event);
          }
        },
      );
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      // 1. Pre-completion microtask cancellation before service completes interrupts
      //    before checkPermission is ever invoked; post-completion microtask cannot
      //    wedge between _checkServiceEnabled and _checkPermission.
      eligible = true;
      final preServiceGate = Completer<bool>();
      gateway
        ..log.clear()
        ..serviceCompleter = preServiceGate;
      final fPreService = preflight.check(canContinue: () => eligible);
      scheduleMicrotask(() => eligible = false);
      preServiceGate.complete(true);
      expect(await fPreService, LocationPreflightOutcome.interrupted);
      expect(gateway.log, ['service']);
      await Future<void>.microtask(() {});

      eligible = true;
      final postServiceGate = Completer<bool>();
      gateway
        ..log.clear()
        ..serviceCompleter = postServiceGate;
      final fPostService = preflight.check(canContinue: () => eligible);
      postServiceGate.complete(true);
      scheduleMicrotask(() => eligible = false);
      expect(await fPostService, LocationPreflightOutcome.interrupted);
      expect(ineligibleCalls, isEmpty);
      await Future<void>.microtask(() {});

      // 2. Post-completion microtask after checkPermission(whileInUse) never invokes
      //    getLocationAccuracy while ineligible.
      eligible = true;
      final permGate = Completer<LocationPermission>();
      final permEntered = Completer<void>();
      gateway
        ..log.clear()
        ..serviceCompleter = null
        ..permissionCompleter = permGate
        ..onPermissionEntered = permEntered;
      final fPerm = preflight.check(canContinue: () => eligible);
      await permEntered.future;
      permGate.complete(LocationPermission.whileInUse);
      scheduleMicrotask(() => eligible = false);
      expect(await fPerm, LocationPreflightOutcome.interrupted);
      expect(ineligibleCalls, isEmpty);
      await Future<void>.microtask(() {});

      // 3. Post-completion microtask after checkPermission(denied) never acquires
      //    the permission lease while ineligible.
      eligible = true;
      final deniedGate = Completer<LocationPermission>();
      final deniedEntered = Completer<void>();
      gateway
        ..log.clear()
        ..permissionCompleter = deniedGate
        ..onPermissionEntered = deniedEntered;
      final fDenied = preflight.requestForExplicitStart(
        canContinue: () => eligible,
      );
      await deniedEntered.future;
      deniedGate.complete(LocationPermission.denied);
      scheduleMicrotask(() => eligible = false);
      expect(await fDenied, LocationPreflightOutcome.interrupted);
      expect(ineligibleCalls, isEmpty);
      await Future<void>.microtask(() {});

      // 4. Native requestPermission(whileInUse) + lease release to fresh checks:
      //    pre-completion cancellation stops before fresh service check; post-completion
      //    microtask never triggers an ineligible gateway call.
      eligible = true;
      final promptGate = Completer<LocationPermission>();
      final promptEntered = Completer<void>();
      gateway
        ..log.clear()
        ..permissionCompleter = null
        ..onPermissionEntered = null
        ..serviceSequence = [true, true]
        ..permissionSequence = [
          LocationPermission.denied,
          LocationPermission.whileInUse,
        ]
        ..requestCompleter = promptGate
        ..onRequestEntered = promptEntered;
      final fPrompt = preflight.requestForExplicitStart(
        canContinue: () => eligible,
      );
      await promptEntered.future;
      promptGate.complete(LocationPermission.whileInUse);
      scheduleMicrotask(() => eligible = false);
      expect(await fPrompt, LocationPreflightOutcome.interrupted);
      expect(lease.isHeld, isFalse);
      expect(ineligibleCalls, isEmpty);
      await Future<void>.microtask(() {});

      // 5. getLocationAccuracy(precise) to final ready outcome:
      //    synchronous completion finishes (isBusy == false) before a later
      //    microtask cancels eligibility; never resolves ready while busy & cancelled.
      eligible = true;
      final accGate = Completer<LocationAccuracyStatus>();
      final accEntered = Completer<void>();
      gateway
        ..log.clear()
        ..requestCompleter = null
        ..onRequestEntered = null
        ..serviceSequence = null
        ..permissionSequence = null
        ..permission = LocationPermission.whileInUse
        ..accuracyCompleter = accGate
        ..onAccuracyEntered = accEntered;
      final fAcc = preflight.check(canContinue: () => eligible);
      await accEntered.future;
      var wasBusyAtAccCancel = false;
      accGate.complete(LocationAccuracyStatus.precise);
      scheduleMicrotask(() {
        wasBusyAtAccCancel = preflight.isBusy;
        eligible = false;
      });
      final accOutcome = await fAcc;
      await Future<void>.microtask(() {});
      expect(wasBusyAtAccCancel, isFalse);
      expect(accOutcome, LocationPreflightOutcome.ready);

      // 6. Gateway exception to final failure/interrupted outcome:
      //    synchronous completion finishes before a later microtask cancels,
      //    while pre-completion microtask cancellation turns failure into interrupted.
      eligible = true;
      final errGate = Completer<bool>();
      gateway
        ..log.clear()
        ..accuracyCompleter = null
        ..onAccuracyEntered = null
        ..serviceCompleter = errGate;
      final fErr = preflight.check(canContinue: () => eligible);
      var wasBusyAtErrCancel = false;
      errGate.completeError(StateError('service error'));
      scheduleMicrotask(() {
        wasBusyAtErrCancel = preflight.isBusy;
        eligible = false;
      });
      final errOutcome = await fErr;
      await Future<void>.microtask(() {});
      expect(wasBusyAtErrCancel, isFalse);
      expect(errOutcome, LocationPreflightOutcome.failure);

      eligible = true;
      final preErrGate = Completer<bool>();
      gateway
        ..log.clear()
        ..serviceCompleter = preErrGate;
      final fPreErr = preflight.check(canContinue: () => eligible);
      scheduleMicrotask(() => eligible = false);
      preErrGate.completeError(StateError('service error'));
      expect(await fPreErr, LocationPreflightOutcome.interrupted);
      expect(ineligibleCalls, isEmpty);
      await Future<void>.microtask(() {});
    });

    test(
      'preserves eligibility invariants across all async helper and continuation boundaries without ineligible gateway or lease calls',
      () async {
        var eligible = true;
        final ineligibleCalls = <String>[];
        final lease = _FakePermissionLease(
          onEvent: (event) {
            if (event == 'lease:acquire' && !eligible) {
              ineligibleCalls.add(event);
            }
          },
        );
        final gateway = _FakeMonitoringGateway(
          onEvent: (event) {
            if (!eligible) {
              ineligibleCalls.add(event);
            }
          },
        );
        final preflight = LocationMonitoringPreflight(
          gateway: gateway,
          isAndroidSupported: () => true,
          tryAcquirePermissionRequest: lease.tryAcquire,
        );

        // 1. Pre-completion microtask cancellation before service completes interrupts
        //    before checkPermission is ever invoked; post-completion microtask cannot
        //    wedge between _checkServiceEnabled and _checkPermission.
        eligible = true;
        final preServiceGate = Completer<bool>();
        gateway
          ..log.clear()
          ..serviceCompleter = preServiceGate;
        final fPreService = preflight.check(canContinue: () => eligible);
        scheduleMicrotask(() => eligible = false);
        preServiceGate.complete(true);
        expect(await fPreService, LocationPreflightOutcome.interrupted);
        expect(gateway.log, ['service']);
        await Future<void>.microtask(() {});

        eligible = true;
        final postServiceGate = Completer<bool>();
        gateway
          ..log.clear()
          ..serviceCompleter = postServiceGate;
        final fPostService = preflight.check(canContinue: () => eligible);
        postServiceGate.complete(true);
        scheduleMicrotask(() => eligible = false);
        expect(await fPostService, LocationPreflightOutcome.interrupted);
        expect(ineligibleCalls, isEmpty);
        await Future<void>.microtask(() {});

        // 2. Post-completion microtask after checkPermission(whileInUse) never invokes
        //    getLocationAccuracy while ineligible.
        eligible = true;
        final permGate = Completer<LocationPermission>();
        final permEntered = Completer<void>();
        gateway
          ..log.clear()
          ..serviceCompleter = null
          ..permissionCompleter = permGate
          ..onPermissionEntered = permEntered;
        final fPerm = preflight.check(canContinue: () => eligible);
        await permEntered.future;
        permGate.complete(LocationPermission.whileInUse);
        scheduleMicrotask(() => eligible = false);
        expect(await fPerm, LocationPreflightOutcome.interrupted);
        expect(ineligibleCalls, isEmpty);
        await Future<void>.microtask(() {});

        // 3. Post-completion microtask after checkPermission(denied) never acquires
        //    the permission lease while ineligible.
        eligible = true;
        final deniedGate = Completer<LocationPermission>();
        final deniedEntered = Completer<void>();
        gateway
          ..log.clear()
          ..permissionCompleter = deniedGate
          ..onPermissionEntered = deniedEntered;
        final fDenied = preflight.requestForExplicitStart(
          canContinue: () => eligible,
        );
        await deniedEntered.future;
        deniedGate.complete(LocationPermission.denied);
        scheduleMicrotask(() => eligible = false);
        expect(await fDenied, LocationPreflightOutcome.interrupted);
        expect(ineligibleCalls, isEmpty);
        await Future<void>.microtask(() {});

        // 4. Native requestPermission(whileInUse) + lease release to fresh checks:
        //    pre-completion cancellation stops before fresh service check; post-completion
        //    microtask never triggers an ineligible gateway call.
        eligible = true;
        final promptGate = Completer<LocationPermission>();
        final promptEntered = Completer<void>();
        gateway
          ..log.clear()
          ..permissionCompleter = null
          ..onPermissionEntered = null
          ..serviceSequence = [true, true]
          ..permissionSequence = [
            LocationPermission.denied,
            LocationPermission.whileInUse,
          ]
          ..requestCompleter = promptGate
          ..onRequestEntered = promptEntered;
        final fPrompt = preflight.requestForExplicitStart(
          canContinue: () => eligible,
        );
        await promptEntered.future;
        promptGate.complete(LocationPermission.whileInUse);
        scheduleMicrotask(() => eligible = false);
        expect(await fPrompt, LocationPreflightOutcome.interrupted);
        expect(lease.isHeld, isFalse);
        expect(ineligibleCalls, isEmpty);
        await Future<void>.microtask(() {});

        // 5. getLocationAccuracy(precise) to final ready outcome:
        //    synchronous completion finishes (isBusy == false) before a later
        //    microtask cancels eligibility; never resolves ready while busy & cancelled.
        eligible = true;
        final accGate = Completer<LocationAccuracyStatus>();
        final accEntered = Completer<void>();
        gateway
          ..log.clear()
          ..requestCompleter = null
          ..onRequestEntered = null
          ..serviceSequence = null
          ..permissionSequence = null
          ..permission = LocationPermission.whileInUse
          ..accuracyCompleter = accGate
          ..onAccuracyEntered = accEntered;
        final fAcc = preflight.check(canContinue: () => eligible);
        await accEntered.future;
        var wasBusyAtAccCancel = false;
        accGate.complete(LocationAccuracyStatus.precise);
        scheduleMicrotask(() {
          wasBusyAtAccCancel = preflight.isBusy;
          eligible = false;
        });
        final accOutcome = await fAcc;
        await Future<void>.microtask(() {});
        expect(wasBusyAtAccCancel, isFalse);
        expect(accOutcome, LocationPreflightOutcome.ready);

        // 6. Gateway exception to final failure/interrupted outcome:
        //    synchronous completion finishes before a later microtask cancels,
        //    while pre-completion microtask cancellation turns failure into interrupted.
        eligible = true;
        final errGate = Completer<bool>();
        gateway
          ..log.clear()
          ..accuracyCompleter = null
          ..onAccuracyEntered = null
          ..serviceCompleter = errGate;
        final fErr = preflight.check(canContinue: () => eligible);
        var wasBusyAtErrCancel = false;
        errGate.completeError(StateError('service error'));
        scheduleMicrotask(() {
          wasBusyAtErrCancel = preflight.isBusy;
          eligible = false;
        });
        final errOutcome = await fErr;
        await Future<void>.microtask(() {});
        expect(wasBusyAtErrCancel, isFalse);
        expect(errOutcome, LocationPreflightOutcome.failure);

        eligible = true;
        final preErrGate = Completer<bool>();
        gateway
          ..log.clear()
          ..serviceCompleter = preErrGate;
        final fPreErr = preflight.check(canContinue: () => eligible);
        scheduleMicrotask(() => eligible = false);
        preErrGate.completeError(StateError('service error'));
        expect(await fPreErr, LocationPreflightOutcome.interrupted);
        expect(ineligibleCalls, isEmpty);
        await Future<void>.microtask(() {});
      },
    );
  });

  group('concurrency and failure handling', () {
    test('enforces shared busy guard synchronously across check and explicit-start overlaps and clears after every outcome', () async {
      final lease = _FakePermissionLease();
      final gateway = _FakeMonitoringGateway();
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      // 1. Overlapping check + check and check + requestForExplicitStart.
      final gate1 = Completer<bool>();
      gateway.serviceCompleter = gate1;
      final f1 = preflight.check(canContinue: () => true);
      expect(preflight.isBusy, isTrue);

      expect(
        await preflight.check(canContinue: () => true),
        LocationPreflightOutcome.busy,
      );
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.busy,
      );
      expect(gateway.serviceCalls, 1);
      expect(lease.acquireAttempts, 0);

      gate1.complete(true);
      expect(await f1, LocationPreflightOutcome.ready);
      expect(preflight.isBusy, isFalse);

      // 2. Overlapping requestForExplicitStart + check and requestForExplicitStart.
      final gate2 = Completer<LocationPermission>();
      final gate2Entered = Completer<void>();
      gateway
        ..serviceCompleter = null
        ..permission = LocationPermission.denied
        ..requestCompleter = gate2
        ..onRequestEntered = gate2Entered;
      final f2 = preflight.requestForExplicitStart(canContinue: () => true);
      expect(preflight.isBusy, isTrue);

      expect(
        await preflight.check(canContinue: () => true),
        LocationPreflightOutcome.busy,
      );
      expect(
        await preflight.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.busy,
      );
      await gate2Entered.future;
      expect(lease.acquireAttempts, 1);

      gate2.complete(LocationPermission.denied);
      expect(await f2, LocationPreflightOutcome.permissionDenied);
      expect(preflight.isBusy, isFalse);
    });

    test('handles gateway exceptions, raw PlatformException, throwing callbacks, and throwing release fail-closed without retries', () async {
      final gateway = _FakeMonitoringGateway();
      final lease = _FakePermissionLease();
      final preflight = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: lease.tryAcquire,
      );

      // 1. Service check error.
      gateway.serviceError = StateError('service boom');
      expect(
        await preflight.check(canContinue: () => true),
        LocationPreflightOutcome.failure,
      );
      expect(gateway.serviceCalls, 1);
      expect(preflight.isBusy, isFalse);
      gateway.serviceError = null;

      // 2. Permission check error when caller loses eligibility -> interrupted.
      var eligible = true;
      final permFailGate = Completer<LocationPermission>();
      final permFailEntered = Completer<void>();
      gateway
        ..permissionCompleter = permFailGate
        ..onPermissionEntered = permFailEntered;
      final fPermFail = preflight.check(canContinue: () => eligible);
      await permFailEntered.future;
      eligible = false;
      permFailGate.completeError(StateError('permission boom'));
      expect(await fPermFail, LocationPreflightOutcome.interrupted);
      expect(preflight.isBusy, isFalse);
      gateway
        ..permissionCompleter = null
        ..onPermissionEntered = null;

      // 3. Raw PlatformException from getLocationAccuracy -> failure, no retry.
      gateway
        ..permission = LocationPermission.whileInUse
        ..accuracyError = PlatformException(
          code: 'PERMISSION_DENIED',
          message: 'sensitive-native-details',
        );
      final accCallsBefore = gateway.accuracyCalls;
      expect(
        await preflight.check(canContinue: () => true),
        LocationPreflightOutcome.failure,
      );
      expect(gateway.accuracyCalls, accCallsBefore + 1);
      expect(preflight.isBusy, isFalse);
      gateway.accuracyError = null;

      // 4. Throwing injected platform, eligibility, and lease callbacks fail closed.
      final brokenPlatform = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => throw StateError('platform callback error'),
      );
      expect(
        await brokenPlatform.check(canContinue: () => true),
        LocationPreflightOutcome.failure,
      );
      expect(brokenPlatform.isBusy, isFalse);

      expect(
        await preflight.check(
          canContinue: () => throw StateError('eligibility callback error'),
        ),
        LocationPreflightOutcome.failure,
      );
      expect(preflight.isBusy, isFalse);

      gateway.permission = LocationPermission.denied;
      final brokenLease = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () =>
            throw StateError('lease acquire error'),
      );
      expect(
        await brokenLease.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.failure,
      );
      expect(brokenLease.isBusy, isFalse);

      // 5. Unexpectedly throwing release callback fails closed (never ready) and clears busy.
      final throwingRelease = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () =>
            () => throw StateError('release error'),
      );
      gateway
        ..permission = LocationPermission.denied
        ..requestResult = LocationPermission.whileInUse;
      expect(
        await throwingRelease.requestForExplicitStart(canContinue: () => true),
        LocationPreflightOutcome.failure,
      );
      expect(throwingRelease.isBusy, isFalse);

      // Throwing release on pre-prompt interruption also fails closed and clears busy.
      var prePromptEligible = true;
      final throwingPrePromptRelease = LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () {
          prePromptEligible = false;
          return () => throw StateError('pre-prompt release error');
        },
      );
      expect(
        await throwingPrePromptRelease.requestForExplicitStart(
          canContinue: () => prePromptEligible,
        ),
        LocationPreflightOutcome.failure,
      );
      expect(throwingPrePromptRelease.isBusy, isFalse);
      expect(gateway.watchCalls, 0);
    });
  });
}

final class _FakePermissionLease {
  _FakePermissionLease({this.onEvent});

  final void Function(String event)? onEvent;

  bool isHeld = false;
  int acquireAttempts = 0;
  int releaseCount = 0;

  PermissionRequestRelease? tryAcquire() {
    acquireAttempts += 1;
    if (isHeld) {
      return null;
    }
    isHeld = true;
    onEvent?.call('lease:acquire');
    var released = false;
    return () {
      if (released) return;
      released = true;
      isHeld = false;
      releaseCount += 1;
      onEvent?.call('lease:release');
    };
  }
}

final class _FakeMonitoringGateway implements LocationMonitoringGateway {
  _FakeMonitoringGateway({this.onEvent});

  final void Function(String event)? onEvent;

  final List<String> log = <String>[];

  bool serviceEnabled = true;
  List<bool>? serviceSequence;
  Completer<bool>? serviceCompleter;
  Object? serviceError;

  LocationPermission permission = LocationPermission.whileInUse;
  List<LocationPermission>? permissionSequence;
  Completer<LocationPermission>? permissionCompleter;
  Completer<void>? onPermissionEntered;
  Object? permissionError;

  LocationPermission requestResult = LocationPermission.whileInUse;
  Completer<LocationPermission>? requestCompleter;
  Completer<void>? onRequestEntered;
  Object? requestError;

  LocationAccuracyStatus accuracyStatus = LocationAccuracyStatus.precise;
  Completer<LocationAccuracyStatus>? accuracyCompleter;
  Completer<void>? onAccuracyEntered;
  Object? accuracyError;

  int serviceCalls = 0;
  int checkCalls = 0;
  int requestCalls = 0;
  int accuracyCalls = 0;
  int watchCalls = 0;

  int get totalCalls =>
      serviceCalls + checkCalls + requestCalls + accuracyCalls + watchCalls;

  void _record(String name) {
    log.add(name);
    onEvent?.call(name);
  }

  @override
  Future<bool> isLocationServiceEnabled() async {
    serviceCalls += 1;
    _record('service');
    if (serviceCompleter != null) {
      return serviceCompleter!.future;
    }
    if (serviceError != null) {
      throw serviceError!;
    }
    if (serviceSequence != null && serviceSequence!.isNotEmpty) {
      return serviceSequence!.removeAt(0);
    }
    return serviceEnabled;
  }

  @override
  Future<LocationPermission> checkPermission() async {
    checkCalls += 1;
    _record('checkPermission');
    if (onPermissionEntered != null && !onPermissionEntered!.isCompleted) {
      onPermissionEntered!.complete();
    }
    if (permissionCompleter != null) {
      return permissionCompleter!.future;
    }
    if (permissionError != null) {
      throw permissionError!;
    }
    if (permissionSequence != null && permissionSequence!.isNotEmpty) {
      return permissionSequence!.removeAt(0);
    }
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requestCalls += 1;
    _record('requestPermission');
    if (onRequestEntered != null && !onRequestEntered!.isCompleted) {
      onRequestEntered!.complete();
    }
    if (requestCompleter != null) {
      return requestCompleter!.future;
    }
    if (requestError != null) {
      throw requestError!;
    }
    return requestResult;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async {
    accuracyCalls += 1;
    _record('getLocationAccuracy');
    if (onAccuracyEntered != null && !onAccuracyEntered!.isCompleted) {
      onAccuracyEntered!.complete();
    }
    if (accuracyCompleter != null) {
      return accuracyCompleter!.future;
    }
    if (accuracyError != null) {
      throw accuracyError!;
    }
    return accuracyStatus;
  }

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    watchCalls += 1;
    _record('watchPositions');
    return const Stream<Position>.empty();
  }
}
