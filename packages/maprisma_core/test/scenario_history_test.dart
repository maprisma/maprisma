import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/settings.dart';
import 'package:maprisma_core/src/protocol_recording.dart';
import 'package:maprisma_core/src/scenario_history.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  const path = {'key': 'llamacpp', 'agent': 'pi', 'model': 'small'};
  const request = {...path, 'goal': 'session'};
  final stamp = 'a' * 64;
  late Directory dir;
  late AppIdentity identity;
  late ScenarioHistory store;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('scenario-test-');
    identity = AppIdentity(
      environment: {'HOME': dir.path, 'XDG_CONFIG_HOME': dir.path},
    );
    store = ScenarioHistory(SettingsStore(identity));
    file = File('${identity.configDir}/benchmark-history.json');
    addTearDown(() => dir.deleteSync(recursive: true));
  });
  List entries([String? current]) =>
      store.lookup(path, current)['entries'] as List;
  void add(int n) {
    final result = store.finish(request, {
      ...request,
      '_scenarioStamp': stamp,
      'advice': 'keep',
      'prompt': 'private content',
      'answer': 'private answer',
      'turns': [
        for (var i = 0; i < 3; i++)
          {
            'ms': n,
            'correct': true,
            'input': 100 + i,
            'content': 'private text',
          },
      ],
    });
    expect(result.containsKey('_scenarioStamp'), isFalse);
    expect(result['saved'], isNull);
  }

  test('three most recent per scenario, binding required for advice', () {
    for (var i = 0; i < 5; i++) {
      add(i);
    }
    store = ScenarioHistory(SettingsStore(identity));
    final runs = entries(stamp).single['runs'] as List;
    expect(runs.map((r) => r['result']['turns'][0]['ms']), [4, 3, 2]);
    expect(runs.every((r) => r['current'] == true), isTrue);
    for (final other in [null, 'b' * 64]) {
      expect(entries(other).single['runs'][0]['current'], isFalse);
    }
    for (final changed in [
      {'key': 'ollama'},
      {'agent': 'hermes'},
      {'model': 'other'},
    ]) {
      expect(store.lookup({...path, ...changed}, stamp)['entries'], isEmpty);
    }
    final saved = file.readAsStringSync();
    for (final value in ['private', 'prompt', 'answer', 'small', 'llamacpp']) {
      expect(saved, isNot(contains(value)));
    }
    expect(file.statSync().mode & 63, 0);
    expect(SettingsStore(identity).load(), isEmpty);
  });
  test('hints are separate, scoped and deletable without losing evidence', () {
    expect(store.saveNote({...request, 'note': '  Longer reports  '}), isTrue);
    add(7);
    expect(entries().single['note'], 'Longer reports');
    expect(
      store.saveNote({...request, 'goal': 'balanced', 'note': 'quicker'}),
      isTrue,
    );
    expect(entries().length, 2);
    expect(store.saveNote({...request, 'note': ''}), isTrue);
    expect(entries().last['note'], '');
    expect(entries().last['runs'], hasLength(1));
    expect(entries().first['note'], 'quicker');
    for (final bad in ['a' * 501, 42, 'bad\x00input']) {
      expect(
        () => store.saveNote({...request, 'note': bad}),
        throwsFormatException,
      );
    }
  });
  test('refusals and mismatched identities are never persisted', () {
    for (final extra in [
      {'refused': 'thermal'},
      {'model': 'other'},
      {'agent': 'hermes'},
      {'goal': 'fast'},
    ]) {
      store.finish(request, {...request, ...extra});
    }
    expect(file.existsSync(), isFalse);
    expect(validScenario(path), isTrue);
    expect(validScenario({...path, 'url': 'remote'}), isFalse);
    expect(validScenario({...path, 'model': '../bad'}), isFalse);
  });
  test('refuse symlinks and do not destroy damaged history', () {
    Directory(identity.configDir).createSync();
    final other = File('${dir.path}/other')..writeAsStringSync('{}');
    Link(file.path).createSync(other.path);
    expect(store.saveNote({...request, 'note': 'example'}), isFalse);
    expect(other.readAsStringSync(), '{}');
    Link(file.path).deleteSync();
    file.writeAsStringSync('invalid');
    expect(store.saveNote({...request, 'note': 'example'}), isFalse);
    expect(file.readAsStringSync(), 'invalid');
  });
  test(
    'reset only seen scores, preserve newer tests, notes and other setups',
    () {
      add(1);
      add(2);
      final runs = entries().single['runs'] as List;
      final id = runs.first['id'];
      final older = runs.last['id'];
      add(3);
      expect(store.saveNote({...request, 'note': 'Keep this'}), isTrue);
      expect(
        store.deleteRuns({
          ...path,
          'model': 'other',
          'ids': [id],
        }),
        isFalse,
      );
      expect(
        store.deleteRuns({
          ...path,
          'ids': [older],
        }),
        isTrue,
      );
      expect(
        store.deleteRuns({
          ...path,
          'ids': [older, id],
        }),
        isFalse,
      );
      expect(entries().single['runs'], hasLength(2));
      expect(
        store.deleteRuns({
          ...path,
          'ids': [id],
        }),
        isTrue,
      );
      final fresh = entries().single['runs'].single;
      expect(fresh['result']['turns'][0]['ms'], 3);
      expect(
        store.deleteRuns({
          ...path,
          'ids': [fresh['id']],
        }),
        isTrue,
      );
      expect(entries().single['runs'], isEmpty);
      expect(entries().single['note'], 'Keep this');
      for (final ids in [
        [],
        [id, id],
        ['bad'],
        [null],
        null,
      ]) {
        expect(
          () => store.deleteRuns({...path, 'ids': ids}),
          throwsFormatException,
        );
      }
    },
  );
  test('reset can span several goals without touching another model', () {
    add(1);
    for (final model in ['small', 'second']) {
      final q = {...path, 'model': model, 'goal': 'fast'};
      store.finish(q, {
        ...q,
        'advice': 'keep',
        'direct': {'ms': 99},
      });
    }
    final ids = [for (final entry in entries()) entry['runs'].single['id']];
    expect(ids, hasLength(2));
    expect(store.deleteRuns({...path, 'ids': ids}), isTrue);
    expect(entries(), isEmpty);
    expect(
      store.lookup({...path, 'model': 'second'}, null)['entries'],
      hasLength(1),
    );
  });

  test('redaction covers note requests and task responses', () {
    for (final method in [
      'models.scenario_note',
      'models.scenarios',
      'tasks.status',
      'tasks.cancel',
    ]) {
      final recorded = redactForRecord(method, {
        'entries': [
          {'note': 'user preference'},
        ],
      });
      expect(jsonEncode(recorded), isNot(contains('user preference')));
    }
  });
}
