import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';

void main() {
  GeofenceEvent makeEvent({
    String ruleId = 'place-42',
    GeofenceEventType type = GeofenceEventType.entered,
    DateTime? occurredAt,
  }) => GeofenceEvent(
    ruleId: ruleId,
    type: type,
    occurredAt: occurredAt ?? DateTime.utc(2027, 1, 1, 12),
  );

  test('defines exactly the four approved types', () {
    expect(GeofenceEventType.values.map((type) => type.name), [
      'presentAtStart',
      'entered',
      'dwelled',
      'exited',
    ]);
  });

  test('preserves the rule, type and time for every type', () {
    for (final type in GeofenceEventType.values) {
      final event = makeEvent(type: type);
      expect(event.ruleId, 'place-42');
      expect(event.type, type);
      expect(event.occurredAt, DateTime.utc(2027, 1, 1, 12));
    }
  });

  test('preserves valid rule IDs exactly', () {
    for (final id in ['a', ' padded ', 'Κανόνας-1', 'Place-42', 'place/42']) {
      expect(makeEvent(ruleId: id).ruleId, id);
    }
  });

  test('rejects empty and whitespace-only rule IDs', () {
    for (final blank in ['', ' ', '\t\n', '\u00A0']) {
      expect(
        () => makeEvent(ruleId: blank),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'ruleId')),
      );
    }
  });

  test('normalizes a local time to the same moment in UTC', () {
    final local = DateTime(2027, 7, 1, 15, 30, 10, 250);
    final occurredAt = makeEvent(occurredAt: local).occurredAt;

    expect(occurredAt.isUtc, isTrue);
    expect(occurredAt.isAtSameMomentAs(local), isTrue);
  });
}
