import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/first_agent_controller.dart';

const original = <String, dynamic>{
  'routes': [
    {'id': 'online'},
    {'id': 'local'},
  ],
  'selected': 'online',
};

void main() {
  test(
    'delayed check shows progress and publishes only a completed snapshot',
    () async {
      final pending = Completer<Map<String, dynamic>>();
      final guide = FirstAgentController(
        read: () => pending.future,
        saveChoice: (_) async {},
      );
      addTearDown(guide.dispose);
      final operation = guide.refresh();
      expect(guide.loading, isTrue);
      expect(guide.data, isEmpty);
      pending.complete(original);
      await operation;
      expect(guide.loading, isFalse);
      expect(guide.data, original);
      expect(guide.errorKey, isNull);
    },
  );

  test(
    'failed refresh retains the checklist and retries only on request',
    () async {
      var calls = 0;
      final guide = FirstAgentController(
        read: () async {
          calls++;
          if (calls == 2) throw StateError('fixture read failure');
          return original;
        },
        saveChoice: (_) async {},
      );
      addTearDown(guide.dispose);
      await guide.refresh();
      await guide.refresh();
      expect(guide.data, original);
      expect(guide.errorKey, contains('could not be checked'));
      expect(calls, 2);
      await guide.retry();
      expect(calls, 3);
      expect(guide.errorKey, isNull);
    },
  );

  test(
    'failed choice keeps the confirmed route and retry saves the intended route',
    () async {
      final choices = <String>[];
      var reads = 0;
      final guide = FirstAgentController(
        read: () async {
          reads++;
          return choices.length > 1
              ? {...original, 'selected': 'local'}
              : original;
        },
        saveChoice: (route) async {
          choices.add(route);
          if (choices.length == 1) throw StateError('fixture save failure');
        },
      );
      addTearDown(guide.dispose);
      await guide.refresh();
      await guide.choose('local');
      expect(guide.data['selected'], 'online');
      expect(guide.errorKey, contains('could not be saved'));
      expect(reads, 1);
      await guide.retry();
      expect(choices, ['local', 'local']);
      expect(reads, 2);
      expect(guide.data['selected'], 'local');
    },
  );

  test(
    'saved choice survives failed refresh without repeating the save',
    () async {
      var reads = 0, saves = 0;
      final guide = FirstAgentController(
        read: () async {
          reads++;
          if (reads == 2) throw StateError('fixture check failure');
          return reads > 2 ? {...original, 'selected': 'local'} : original;
        },
        saveChoice: (_) async {
          saves++;
        },
      );
      addTearDown(guide.dispose);
      await guide.refresh();
      await guide.choose('local');
      expect(guide.data['selected'], 'local');
      expect(guide.data['routes'], original['routes']);
      expect(guide.errorKey, contains('could not be checked'));
      await guide.retry();
      expect(saves, 1);
      expect(guide.errorKey, isNull);
    },
  );

  test('pending check blocks duplicate refresh and route selection', () async {
    var reads = 0, saves = 0;
    final pending = Completer<Map<String, dynamic>>();
    final guide = FirstAgentController(
      read: () {
        reads++;
        return pending.future;
      },
      saveChoice: (_) async {
        saves++;
      },
    );
    addTearDown(guide.dispose);
    final first = guide.refresh();
    await guide.refresh();
    await guide.choose('local');
    await guide.retry();
    expect(reads, 1);
    expect(saves, 0);
    pending.complete(original);
    await first;
  });

  test('leaving and reopening ignores the earlier late read', () async {
    final old = Completer<Map<String, dynamic>>();
    var reads = 0;
    final guide = FirstAgentController(
      read: () => ++reads == 1
          ? old.future
          : Future.value({...original, 'selected': 'local'}),
      saveChoice: (_) async {},
    );
    addTearDown(guide.dispose);
    final first = guide.refresh();
    guide.cancelPending();
    await guide.refresh();
    old.complete(original);
    await first;
    expect(guide.data['selected'], 'local');
    expect(guide.loading, isFalse);
    expect(guide.errorKey, isNull);
  });

  test('reopening can replace a read still running on another page', () async {
    final old = Completer<Map<String, dynamic>>();
    var reads = 0;
    final guide = FirstAgentController(
      read: () => ++reads == 1
          ? old.future
          : Future.value({...original, 'selected': 'local'}),
      saveChoice: (_) async {},
    );
    addTearDown(guide.dispose);
    final first = guide.refresh();
    await guide.refresh(replace: true);
    old.completeError(StateError('old failed read'));
    await first;
    expect(guide.data['selected'], 'local');
    expect(guide.errorKey, isNull);
  });

  test(
    'invalid snapshot is a failed check rather than an empty catalog',
    () async {
      var reads = 0;
      final guide = FirstAgentController(
        read: () async => ++reads == 1 ? original : {'ok': true},
        saveChoice: (_) async {},
      );
      addTearDown(guide.dispose);
      await guide.refresh();
      await guide.refresh();
      expect(guide.data, original);
      expect(guide.errorKey, contains('could not be checked'));
    },
  );

  test('disposed controller ignores late completion', () async {
    final pending = Completer<Map<String, dynamic>>();
    final guide = FirstAgentController(
      read: () => pending.future,
      saveChoice: (_) async {},
    );
    var changes = 0;
    guide.addListener(() => changes++);
    final operation = guide.refresh();
    guide.dispose();
    pending.complete(original);
    await operation;
    expect(changes, 1);
    expect(guide.data, isEmpty);
  });
}
