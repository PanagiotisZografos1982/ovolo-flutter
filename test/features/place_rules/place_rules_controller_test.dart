import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/place_rule_mapper.dart';
import 'package:ovolo/core/database/place_rule_repository.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  late PlaceRulesController controller;
  late Future<List<PlaceRule>> Function() loadRules;
  late List<PlaceRulesState> states;
  late int loadCount;

  PlaceRule makeRule(String id, {bool isEnabled = true}) => PlaceRule(
    id: id,
    placeLabel: 'Place $id',
    latitude: 35.17,
    longitude: 33.36,
    radiusMeters: 100,
    isEnabled: isEnabled,
  );

  setUp(() {
    states = [];
    loadCount = 0;
    loadRules = () async => [makeRule('a')];

    controller = PlaceRulesController(
      loadRules: () {
        loadCount++;
        return loadRules();
      },
    );
    controller.addListener(() => states.add(controller.state));
  });

  test('starts idle without loading', () {
    addTearDown(controller.dispose);

    expect(controller.state, PlaceRulesState.idle);
    expect(controller.rules, isEmpty);
    expect(controller.isLoading, isFalse);
    expect(controller.canLoad, isTrue);
    expect(controller.statusText, 'Οι τοποθεσίες δεν έχουν φορτωθεί ακόμη.');
    expect(controller.errorMessage, isNull);
    expect(states, isEmpty);
    expect(loadCount, 0);
  });

  test('notifies loading and success in order', () async {
    addTearDown(controller.dispose);

    final pending = Completer<List<PlaceRule>>();
    loadRules = () => pending.future;

    final load = controller.load();

    expect(states, [PlaceRulesState.loading]);
    expect(controller.isLoading, isTrue);
    expect(controller.canLoad, isFalse);
    expect(controller.statusText, 'Γίνεται φόρτωση των τοποθεσιών…');

    final rule = makeRule('a');
    pending.complete([rule]);
    await load;

    expect(states, [PlaceRulesState.loading, PlaceRulesState.success]);
    expect(controller.rules.single, same(rule));
    expect(controller.canLoad, isTrue);
    expect(controller.statusText, 'Οι τοποθεσίες φορτώθηκαν.');
    expect(controller.errorMessage, isNull);
  });

  test('treats an empty list as success', () async {
    addTearDown(controller.dispose);

    loadRules = () async => [];
    await controller.load();

    expect(controller.state, PlaceRulesState.success);
    expect(controller.rules, isEmpty);
    expect(controller.statusText, 'Δεν υπάρχουν αποθηκευμένες τοποθεσίες.');
    expect(controller.errorMessage, isNull);
  });

  test('preserves the original rule order', () async {
    addTearDown(controller.dispose);

    loadRules = () async => [makeRule('c'), makeRule('a'), makeRule('b')];
    await controller.load();

    expect(controller.rules.map((rule) => rule.id), ['c', 'a', 'b']);
  });

  test('includes disabled rules', () async {
    addTearDown(controller.dispose);

    loadRules = () async => [makeRule('a', isEnabled: false), makeRule('b')];
    await controller.load();

    expect(controller.rules.map((rule) => rule.isEnabled), [false, true]);
  });

  test('exposes an unmodifiable list', () async {
    addTearDown(controller.dispose);

    expect(() => controller.rules.add(makeRule('x')), throwsUnsupportedError);

    await controller.load();

    expect(() => controller.rules.add(makeRule('x')), throwsUnsupportedError);
    expect(() => controller.rules.clear(), throwsUnsupportedError);
    expect(controller.rules.single.id, 'a');
  });

  test('is unaffected by changes to the source list', () async {
    addTearDown(controller.dispose);

    final source = [makeRule('a'), makeRule('b')];
    loadRules = () async => source;
    await controller.load();

    source
      ..removeLast()
      ..[0] = makeRule('x');

    expect(controller.rules.map((rule) => rule.id), ['a', 'b']);
  });

  test('reports a load failure without exposing its details', () async {
    addTearDown(controller.dispose);

    loadRules = () async => throw const FormatException('latitude 35.17');
    await controller.load();

    expect(states, [PlaceRulesState.loading, PlaceRulesState.failure]);
    expect(controller.rules, isEmpty);
    expect(controller.canLoad, isTrue);
    expect(controller.statusText, 'Δεν ήταν δυνατή η φόρτωση των τοποθεσιών.');
    expect(controller.errorMessage, 'Παρουσιάστηκε πρόβλημα. Δοκίμασε ξανά.');
  });

  test('handles a synchronous loader exception', () async {
    addTearDown(controller.dispose);

    loadRules = () => throw StateError('closed');
    await controller.load();

    expect(controller.state, PlaceRulesState.failure);
    expect(controller.canLoad, isTrue);
  });

  test('succeeds on retry after a failure', () async {
    addTearDown(controller.dispose);

    loadRules = () async => throw StateError('failed');
    await controller.load();

    loadRules = () async => [makeRule('a')];
    await controller.load();

    expect(states, [
      PlaceRulesState.loading,
      PlaceRulesState.failure,
      PlaceRulesState.loading,
      PlaceRulesState.success,
    ]);
    expect(controller.rules.single.id, 'a');
    expect(controller.errorMessage, isNull);
    expect(loadCount, 2);
  });

  test('keeps the previous rules when a reload fails', () async {
    addTearDown(controller.dispose);

    await controller.load();

    final pending = Completer<List<PlaceRule>>();
    loadRules = () => pending.future;
    final reload = controller.load();

    expect(controller.state, PlaceRulesState.loading);
    expect(controller.rules.single.id, 'a');

    pending.completeError(StateError('failed'));
    await reload;

    expect(controller.state, PlaceRulesState.failure);
    expect(controller.rules.single.id, 'a');
    expect(controller.statusText, 'Δεν ήταν δυνατή η φόρτωση των τοποθεσιών.');
    expect(controller.errorMessage, isNotNull);
  });

  test('replaces the previous rules when a reload succeeds', () async {
    addTearDown(controller.dispose);

    await controller.load();

    loadRules = () async => [];
    await controller.load();

    expect(controller.state, PlaceRulesState.success);
    expect(controller.rules, isEmpty);
  });

  test('ignores overlapping loads', () async {
    addTearDown(controller.dispose);

    final pending = Completer<List<PlaceRule>>();
    loadRules = () => pending.future;

    final first = controller.load();
    await controller.load();
    await controller.load();

    expect(loadCount, 1);
    expect(states, [PlaceRulesState.loading]);

    pending.complete([makeRule('a')]);
    await first;

    expect(states, [PlaceRulesState.loading, PlaceRulesState.success]);
  });

  test('ignores a successful result after disposal', () async {
    final pending = Completer<List<PlaceRule>>();
    loadRules = () => pending.future;

    final load = controller.load();
    controller.dispose();
    pending.complete([makeRule('a')]);
    await load;

    expect(states, [PlaceRulesState.loading]);
    expect(controller.state, PlaceRulesState.idle);
    expect(controller.rules, isEmpty);
  });

  test('ignores a failed result after disposal', () async {
    final pending = Completer<List<PlaceRule>>();
    loadRules = () => pending.future;

    final load = controller.load();
    controller.dispose();
    pending.completeError(StateError('failed'));
    await load;

    expect(states, [PlaceRulesState.loading]);
    expect(controller.state, PlaceRulesState.idle);
    expect(controller.errorMessage, isNull);
  });

  test('does not start a load after disposal', () async {
    controller.dispose();
    await controller.load();

    expect(controller.canLoad, isFalse);
    expect(loadCount, 0);
    expect(states, isEmpty);
  });

  test('fromRepository loads all rules without closing the database', () async {
    final database = _FakeDatabase([
      PlaceRuleMapper.toMap(makeRule('b', isEnabled: false)),
      PlaceRuleMapper.toMap(makeRule('a')),
    ]);
    final fromRepository = PlaceRulesController.fromRepository(
      PlaceRuleRepository(database),
    );

    expect(database.queryCount, 0);

    await fromRepository.load();

    expect(fromRepository.state, PlaceRulesState.success);
    expect(fromRepository.rules.map((rule) => rule.id), ['b', 'a']);
    expect(database.queryCount, 1);
    expect(database.lastWhere, isNull);

    fromRepository.dispose();

    expect(database.closeCount, 0);
  });

  group('mutations', () {
    late List<PlaceRule> stored;
    late List<String> calls;
    late Future<List<PlaceRule>> Function() read;
    late Future<void> Function(PlaceRule rule) insert;
    late Future<bool> Function(PlaceRule rule) update;
    late Future<bool> Function(String id) delete;
    late PlaceRulesController editor;
    late List<PlaceRulesState> transitions;

    Iterable<String> ids() => editor.rules.map((rule) => rule.id);

    Future<void> loadEditor() async {
      await editor.load();
      calls.clear();
      transitions.clear();
    }

    /// Tries every kind of change with input that would otherwise be valid.
    Future<Set<PlaceRuleMutationResult>> tryAll(
      PlaceRulesController target,
    ) async => {
      await target.createRule(makeRule('new')),
      await target.updateRule(makeRule('a')),
      await target.setRuleEnabled('a', false),
      await target.deleteRule('a'),
    };

    void expectSameExceptEnabled(PlaceRule actual, PlaceRule original) {
      expect(actual.id, original.id);
      expect(actual.placeLabel, original.placeLabel);
      expect(actual.latitude, original.latitude);
      expect(actual.longitude, original.longitude);
      expect(actual.radiusMeters, original.radiusMeters);
      expect(actual.categoryId, original.categoryId);
      expect(actual.isEnabled, !original.isEnabled);
    }

    setUp(() {
      stored = [makeRule('b', isEnabled: false), makeRule('a')];
      calls = [];
      transitions = [];

      read = () async => stored;
      // Inserted first so that an appended local copy would be noticed.
      insert = (rule) async => stored.insert(0, rule);
      update = (rule) async {
        final index = stored.indexWhere((item) => item.id == rule.id);
        if (index < 0) return false;
        stored[index] = rule;
        return true;
      };
      delete = (id) async {
        final before = stored.length;
        stored.removeWhere((item) => item.id == id);
        return stored.length < before;
      };

      editor = PlaceRulesController(
        loadRules: () {
          calls.add('load');
          return read();
        },
        insertRule: (rule) {
          calls.add('insert ${rule.id}');
          return insert(rule);
        },
        updateRule: (rule) {
          calls.add('update ${rule.id}');
          return update(rule);
        },
        deleteRule: (id) {
          calls.add('delete $id');
          return delete(id);
        },
      );
      editor.addListener(() => transitions.add(editor.state));
    });

    test('creates a rule and refreshes in repository order', () async {
      addTearDown(editor.dispose);
      await loadEditor();

      final rule = makeRule('new');
      final result = await editor.createRule(rule);

      expect(result, PlaceRuleMutationResult.applied);
      expect(calls, ['insert new', 'load']);
      expect(ids(), ['new', 'b', 'a']);
      expect(editor.rules.first, same(rule));
      expect(editor.state, PlaceRulesState.success);
      expect(editor.errorMessage, isNull);
    });

    test('updates an existing rule and refreshes', () async {
      addTearDown(editor.dispose);
      await loadEditor();

      final edited = editor.rules.last.copyWith(
        placeLabel: 'Edited',
        radiusMeters: 250,
      );
      final result = await editor.updateRule(edited);

      expect(result, PlaceRuleMutationResult.applied);
      expect(calls, ['update a', 'load']);
      expect(ids(), ['b', 'a']);
      expect(editor.rules.last, same(edited));
    });

    for (final wasEnabled in [false, true]) {
      final action = wasEnabled ? 'disables an enabled' : 'enables a disabled';

      test('$action rule and preserves its other properties', () async {
        addTearDown(editor.dispose);
        final original = PlaceRule(
          id: 'cafe',
          placeLabel: 'Cafe',
          latitude: 34.68,
          longitude: 33.04,
          radiusMeters: 75.5,
          categoryId: 'coffee',
          isEnabled: wasEnabled,
        );
        stored.add(original);
        await loadEditor();

        final result = await editor.setRuleEnabled('cafe', !wasEnabled);

        expect(result, PlaceRuleMutationResult.applied);
        expect(calls, ['update cafe', 'load']);
        expect(ids(), ['b', 'a', 'cafe']);
        expectSameExceptEnabled(editor.rules.last, original);
      });
    }

    test('deletes an existing rule and refreshes', () async {
      addTearDown(editor.dispose);
      await loadEditor();

      final result = await editor.deleteRule('b');

      expect(result, PlaceRuleMutationResult.applied);
      expect(calls, ['delete b', 'load']);
      expect(ids(), ['a']);
    });

    test('shows the empty state after deleting the last rule', () async {
      addTearDown(editor.dispose);
      stored = [makeRule('a')];
      await loadEditor();

      final result = await editor.deleteRule('a');

      expect(result, PlaceRuleMutationResult.applied);
      expect(editor.state, PlaceRulesState.success);
      expect(editor.rules, isEmpty);
      expect(editor.statusText, 'Δεν υπάρχουν αποθηκευμένες τοποθεσίες.');
    });

    test('keeps the refreshed list immutable and independent', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      await editor.createRule(makeRule('new'));

      expect(() => editor.rules.clear(), throwsUnsupportedError);

      stored.clear();

      expect(ids(), ['new', 'b', 'a']);
    });

    test('stays mutating until the refresh completes', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      final writing = Completer<bool>();
      final reading = Completer<List<PlaceRule>>();
      update = (_) => writing.future;
      read = () => reading.future;

      final mutation = editor.updateRule(makeRule('a'));

      expect(transitions, [PlaceRulesState.mutating]);
      expect(editor.isMutating, isTrue);
      expect(editor.isBusy, isTrue);
      expect(editor.isLoading, isFalse);
      expect(editor.canLoad, isFalse);
      expect(editor.canMutate, isFalse);
      expect(editor.statusText, 'Γίνεται ενημέρωση των τοποθεσιών…');

      writing.complete(true);
      await pumpEventQueue();

      expect(calls, ['update a', 'load']);
      expect(transitions, [PlaceRulesState.mutating]);

      reading.complete([makeRule('a')]);

      expect(await mutation, PlaceRuleMutationResult.applied);
      expect(transitions, [PlaceRulesState.mutating, PlaceRulesState.success]);
      expect(editor.isBusy, isFalse);
      expect(editor.canMutate, isTrue);
    });

    test('rejects changes before the first load', () async {
      addTearDown(editor.dispose);

      expect(editor.canMutate, isFalse);
      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      expect(calls, isEmpty);
      expect(transitions, isEmpty);
    });

    test('rejects changes after a failed load', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      read = () async => throw StateError('failed');
      await loadEditor();

      expect(editor.state, PlaceRulesState.failure);
      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      expect(calls, isEmpty);
      expect(transitions, isEmpty);
    });

    test('rejects changes with a read-only controller', () async {
      addTearDown(controller.dispose);
      await controller.load();
      states.clear();

      expect(controller.canMutate, isFalse);
      expect(await tryAll(controller), {PlaceRuleMutationResult.notReady});
      expect(controller.state, PlaceRulesState.success);
      expect(states, isEmpty);
      expect(loadCount, 1);
    });

    test('rejects creation with a loaded ID', () async {
      addTearDown(editor.dispose);
      await loadEditor();

      final result = await editor.createRule(makeRule('a'));

      expect(result, PlaceRuleMutationResult.duplicateId);
      expect(calls, isEmpty);
      expect(transitions, isEmpty);
      expect(editor.canMutate, isTrue);
    });

    test('rejects changes to an unknown ID without writing', () async {
      addTearDown(editor.dispose);
      await loadEditor();

      expect(
        await editor.updateRule(makeRule('x')),
        PlaceRuleMutationResult.notFound,
      );
      expect(
        await editor.setRuleEnabled('x', true),
        PlaceRuleMutationResult.notFound,
      );
      expect(await editor.deleteRule('x'), PlaceRuleMutationResult.notFound);
      expect(calls, isEmpty);
      expect(transitions, isEmpty);
      expect(editor.canMutate, isTrue);
    });

    test('does not write an unchanged enablement', () async {
      addTearDown(editor.dispose);
      await loadEditor();

      expect(
        await editor.setRuleEnabled('a', true),
        PlaceRuleMutationResult.unchanged,
      );
      expect(
        await editor.setRuleEnabled('b', false),
        PlaceRuleMutationResult.unchanged,
      );
      expect(calls, isEmpty);
      expect(transitions, isEmpty);
    });

    final affectingNoRow = <String, Future<PlaceRuleMutationResult> Function()>{
      'an update': () => editor.updateRule(makeRule('a')),
      'an enablement change': () => editor.setRuleEnabled('a', false),
      'a delete': () => editor.deleteRule('a'),
    };

    for (final MapEntry(key: name, value: mutate) in affectingNoRow.entries) {
      test('invalidates the list when $name affects no row', () async {
        addTearDown(editor.dispose);
        await loadEditor();
        stored.removeLast();

        expect(await mutate(), PlaceRuleMutationResult.notFound);
        expect(calls, hasLength(1));
        expect(transitions, [
          PlaceRulesState.mutating,
          PlaceRulesState.failure,
        ]);
        expect(ids(), ['b', 'a']);
        expect(editor.canMutate, isFalse);
        expect(editor.statusText, 'Η τοποθεσία δεν βρέθηκε.');
        expect(
          editor.errorMessage,
          'Η τοποθεσία δεν υπάρχει πλέον. Ανανέωσε τη λίστα.',
        );
      });
    }

    final writes = <String, Future<PlaceRuleMutationResult> Function()>{
      'insert': () => editor.createRule(makeRule('new')),
      'update': () => editor.updateRule(makeRule('a')),
      'delete': () => editor.deleteRule('a'),
    };

    for (final MapEntry(key: name, value: mutate) in writes.entries) {
      for (final isSynchronous in [true, false]) {
        final kind = isSynchronous ? 'a synchronous' : 'an asynchronous';

        test('reports $kind $name error safely', () async {
          addTearDown(editor.dispose);
          await loadEditor();

          const error = FormatException('INSERT latitude 35.17');
          Future<bool> fail() =>
              isSynchronous ? throw error : Future.error(error);
          insert = (_) => fail();
          update = (_) => fail();
          delete = (_) => fail();

          expect(await mutate(), PlaceRuleMutationResult.writeFailed);
          expect(calls, hasLength(1));
          expect(transitions, [
            PlaceRulesState.mutating,
            PlaceRulesState.failure,
          ]);
          expect(ids(), ['b', 'a']);
          expect(editor.statusText, 'Η αλλαγή δεν επιβεβαιώθηκε.');
          expect(
            editor.errorMessage,
            'Δεν ήταν δυνατό να επιβεβαιωθεί αν η αλλαγή αποθηκεύτηκε. '
            'Ανανέωσε τη λίστα για να ελέγξεις.',
          );
        });
      }
    }

    test('reports a saved change when the refresh fails', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      read = () async => throw StateError('failed');

      final result = await editor.createRule(makeRule('new'));

      expect(result, PlaceRuleMutationResult.appliedNotRefreshed);
      expect(calls, ['insert new', 'load']);
      expect(stored, hasLength(3));
      expect(ids(), ['b', 'a']);
      expect(transitions, [PlaceRulesState.mutating, PlaceRulesState.failure]);
      expect(editor.statusText, 'Η λίστα των τοποθεσιών δεν ανανεώθηκε.');
      expect(
        editor.errorMessage,
        'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα δεν ανανεώθηκε. '
        'Δοκίμασε ανανέωση.',
      );
    });

    test('recovers from a failed refresh after an explicit reload', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      read = () async => throw StateError('failed');
      await editor.createRule(makeRule('new'));
      calls.clear();

      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      expect(calls, isEmpty);

      read = () async => stored;
      await editor.load();

      expect(calls, ['load']);
      expect(ids(), ['new', 'b', 'a']);
      expect(editor.state, PlaceRulesState.success);
      expect(editor.errorMessage, isNull);
      expect(await editor.deleteRule('new'), PlaceRuleMutationResult.applied);
    });

    test('blocks changes after a failed write until a reload works', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      final workingDelete = delete;
      delete = (_) async => throw StateError('failed');
      await editor.deleteRule('a');
      delete = workingDelete;
      calls.clear();

      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});

      read = () async => throw StateError('failed');
      await editor.load();

      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      expect(editor.errorMessage, 'Παρουσιάστηκε πρόβλημα. Δοκίμασε ξανά.');

      read = () async => stored;
      await editor.load();

      expect(calls, ['load', 'load']);
      expect(editor.errorMessage, isNull);
      expect(await editor.deleteRule('a'), PlaceRuleMutationResult.applied);
    });

    test('rejects loads and changes during a write and its refresh', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      final writing = Completer<void>();
      final reading = Completer<List<PlaceRule>>();
      insert = (_) => writing.future;
      read = () => reading.future;

      final mutation = editor.createRule(makeRule('new'));

      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      await editor.load();
      expect(calls, ['insert new']);

      writing.complete();
      await pumpEventQueue();
      expect(calls, ['insert new', 'load']);

      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      await editor.load();
      expect(calls, ['insert new', 'load']);

      reading.complete(stored);

      expect(await mutation, PlaceRuleMutationResult.applied);
      expect(transitions, [PlaceRulesState.mutating, PlaceRulesState.success]);
    });

    test('rejects changes during a load', () async {
      addTearDown(editor.dispose);
      await loadEditor();
      final reading = Completer<List<PlaceRule>>();
      read = () => reading.future;

      final reload = editor.load();

      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      expect(calls, ['load']);

      reading.complete(stored);
      await reload;

      expect(transitions, [PlaceRulesState.loading, PlaceRulesState.success]);
    });

    test('does not refresh when disposed during a successful write', () async {
      await loadEditor();
      final writing = Completer<bool>();
      update = (_) => writing.future;

      final mutation = editor.updateRule(makeRule('a'));
      editor.dispose();
      writing.complete(true);

      expect(await mutation, PlaceRuleMutationResult.appliedNotRefreshed);
      expect(calls, ['update a']);
      expect(transitions, [PlaceRulesState.mutating]);
      expect(editor.state, PlaceRulesState.idle);
      expect(editor.rules, isEmpty);
    });

    test('stays silent when disposed during an unsuccessful write', () async {
      for (final (complete, expected)
          in <(void Function(Completer<bool>), PlaceRuleMutationResult)>[
            (
              (write) => write.complete(false),
              PlaceRuleMutationResult.notFound,
            ),
            (
              (write) => write.completeError(StateError('failed')),
              PlaceRuleMutationResult.writeFailed,
            ),
          ]) {
        final writing = Completer<bool>();
        final notified = <PlaceRulesState>[];
        final disposable = PlaceRulesController(
          loadRules: () async => stored,
          insertRule: insert,
          updateRule: update,
          deleteRule: (_) => writing.future,
        );
        await disposable.load();
        disposable.addListener(() => notified.add(disposable.state));

        final mutation = disposable.deleteRule('a');
        disposable.dispose();
        complete(writing);

        expect(await mutation, expected);
        expect(notified, [PlaceRulesState.mutating]);
        expect(disposable.state, PlaceRulesState.idle);
        expect(disposable.errorMessage, isNull);
      }
    });

    test('discards the list when disposed during the refresh', () async {
      await loadEditor();
      final reading = Completer<List<PlaceRule>>();
      read = () => reading.future;

      final mutation = editor.deleteRule('b');
      await pumpEventQueue();
      expect(calls, ['delete b', 'load']);

      editor.dispose();
      reading.complete(stored);

      expect(await mutation, PlaceRuleMutationResult.appliedNotRefreshed);
      expect(transitions, [PlaceRulesState.mutating]);
      expect(editor.state, PlaceRulesState.idle);
      expect(editor.rules, isEmpty);
    });

    test('starts no operation after disposal', () async {
      await loadEditor();
      editor.dispose();

      expect(editor.canLoad, isFalse);
      expect(editor.canMutate, isFalse);
      expect(await tryAll(editor), {PlaceRuleMutationResult.notReady});
      await editor.load();
      expect(calls, isEmpty);
      expect(transitions, isEmpty);
    });

    test('fromRepository writes through the repository', () async {
      final database = _FakeDatabase([PlaceRuleMapper.toMap(makeRule('a'))]);
      final fromRepository = PlaceRulesController.fromRepository(
        PlaceRuleRepository(database),
      );
      await fromRepository.load();

      expect(
        await fromRepository.createRule(makeRule('b')),
        PlaceRuleMutationResult.applied,
      );
      expect(fromRepository.rules.map((rule) => rule.id), ['a', 'b']);

      expect(
        await fromRepository.updateRule(
          makeRule('b').copyWith(placeLabel: 'Edited'),
        ),
        PlaceRuleMutationResult.applied,
      );
      expect(fromRepository.rules.last.placeLabel, 'Edited');

      expect(
        await fromRepository.setRuleEnabled('b', false),
        PlaceRuleMutationResult.applied,
      );
      expect(fromRepository.rules.last.placeLabel, 'Edited');
      expect(fromRepository.rules.last.isEnabled, isFalse);

      expect(
        await fromRepository.deleteRule('a'),
        PlaceRuleMutationResult.applied,
      );
      expect(fromRepository.rules.map((rule) => rule.id), ['b']);

      expect(database.writes, [
        'insert place_rules b',
        'update place_rules b',
        'update place_rules b',
        'delete place_rules a',
      ]);
      expect(database.queryCount, 5);

      fromRepository.dispose();

      expect(database.closeCount, 0);
    });
  });
}

/// Supports only the calls the repository needs; anything else throws.
///
/// Updates and deletes assume a single ID argument and run no SQL.
final class _FakeDatabase implements Database {
  _FakeDatabase(this._rows);

  final List<Map<String, Object?>> _rows;
  int queryCount = 0;
  int closeCount = 0;
  String? lastWhere;
  final List<String> writes = [];

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    queryCount++;
    lastWhere = where;
    return _rows;
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    writes.add('insert $table ${values['id']}');
    _rows.add(values);
    return _rows.length;
  }

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final id = whereArgs!.single;
    writes.add('update $table $id');
    final index = _rows.indexWhere((row) => row['id'] == id);
    if (index < 0) return 0;
    _rows[index] = {..._rows[index], ...values};
    return 1;
  }

  @override
  Future<int> delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    final id = whereArgs!.single;
    writes.add('delete $table $id');
    final before = _rows.length;
    _rows.removeWhere((row) => row['id'] == id);
    return before - _rows.length;
  }

  @override
  Future<void> close() async => closeCount++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
