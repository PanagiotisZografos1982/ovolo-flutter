import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/monitoring/location_permission_lease.dart';

void main() {
  test('lease is exclusive, idempotent and owner-scoped', () {
    final lease = LocationPermissionLease();
    final ownerA = Object();
    final ownerB = Object();

    final releaseA = lease.tryAcquire(ownerA);
    expect(releaseA, isNotNull);
    expect(lease.tryAcquire(ownerB), isNull);

    releaseA!();
    releaseA();
    expect(lease.tryAcquire(ownerB), isNotNull);
  });
}
