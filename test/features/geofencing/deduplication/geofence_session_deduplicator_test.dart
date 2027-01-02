import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/deduplication/geofence_session_deduplicator.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';

GeofenceEvent _event(String id, GeofenceEventType type) =>
    GeofenceEvent(ruleId: id, type: type, occurredAt: DateTime.utc(2027));

void main() {
  test('deduplicates arrival and dwell per rule within one session', () {
    final dedup = GeofenceSessionDeduplicator()..beginNewExplicitSession();

    final arrival = _event('a', GeofenceEventType.entered);
    final dwell = _event('a', GeofenceEventType.dwelled);
    expect(
      dedup.consume(events: [arrival], isBatchValid: () => true),
      hasLength(1),
    );
    expect(dedup.consume(events: [arrival], isBatchValid: () => true), isEmpty);
    expect(
      dedup.consume(events: [dwell], isBatchValid: () => true),
      hasLength(1),
    );
  });

  test(
    'stale batch does not consume state and new session resets candidates',
    () {
      final dedup = GeofenceSessionDeduplicator();
      dedup.beginNewExplicitSession();

      final event = _event('a', GeofenceEventType.entered);
      expect(
        dedup.consume(events: [event], isBatchValid: () => false),
        isEmpty,
      );
      expect(
        dedup.consume(events: [event], isBatchValid: () => true),
        hasLength(1),
      );

      dedup.beginNewExplicitSession();
      expect(
        dedup.consume(events: [event], isBatchValid: () => true),
        hasLength(1),
      );
    },
  );

  test('presentAtStart and exit are not notification candidates', () {
    final dedup = GeofenceSessionDeduplicator()..beginNewExplicitSession();
    expect(
      dedup.consume(
        events: [
          _event('a', GeofenceEventType.presentAtStart),
          _event('a', GeofenceEventType.exited),
        ],
        isBatchValid: () => true,
      ),
      isEmpty,
    );
  });

  test('distinct rules and deterministic event order remain separate', () {
    final dedup = GeofenceSessionDeduplicator()..beginNewExplicitSession();
    final candidates = dedup.consume(
      events: [
        _event('b', GeofenceEventType.entered),
        _event('a', GeofenceEventType.entered),
        _event('b', GeofenceEventType.dwelled),
      ],
      isBatchValid: () => true,
    );
    expect(candidates.map((event) => '${event.ruleId}:${event.type.name}'), [
      'b:entered',
      'a:entered',
      'b:dwelled',
    ]);
  });

  test('mid-batch invalidation does not consume deduplication eligibility for later valid events', () {
    final dedup = GeofenceSessionDeduplicator()..beginNewExplicitSession();
    var validChecks = 0;

    // Batch has two events: valid for the first check, invalidated before second event completes.
    final dropped = dedup.consume(
      events: [
        _event('a', GeofenceEventType.entered),
        _event('b', GeofenceEventType.entered),
      ],
      isBatchValid: () {
        validChecks += 1;
        return validChecks <=
            2; // true before loop & for event 1, false on event 2
      },
    );
    expect(dropped, isEmpty);

    // Because the batch was rejected, rule 'a' MUST remain eligible for a later valid batch!
    final later = dedup.consume(
      events: [_event('a', GeofenceEventType.entered)],
      isBatchValid: () => true,
    );
    expect(later, hasLength(1));
    expect(later.single.ruleId, 'a');
  });
}
