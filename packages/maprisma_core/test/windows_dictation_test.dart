@TestOn('windows')
library;

import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/dictation.dart';
import 'package:maprisma_core/src/windows_dictation.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'support/private_fixture.dart';
import 'support/provider_helper.dart';

class _Input implements MicrophoneInput {
  bool closed = false;
  @override
  List<int> read(bool finish) {
    expect(closed, isFalse);
    return List.filled(3200, 0);
  }

  @override
  void close() {
    expect(closed, isFalse);
    closed = true;
  }
}

void main() {
  late Directory home;
  late File helper;
  late CoreService core;
  late DictationService service;
  late _Input mic;
  File fixture(String name) => File(p.join(home.path, name));
  setUpAll(() async {
    final dir = Directory.systemTemp.createTempSync('speech-helper-');
    addTearDown(() => dir.deleteSync(recursive: true));
    await buildProviderHelper(
      dir,
      'speech',
      sourceName: 'dictation_helper.dart',
    );
    helper = File(p.join(dir.path, 'speech.exe'));
  });
  setUp(() {
    home = Directory.systemTemp.createTempSync('speech-test-');
    helper.copySync(fixture('curl.exe').path);
    core = CoreService(
      environment: {
        ...helperEnvironment(home),
        'MAPRISMA_DESKTOP': 'generic',
        'MAPRISMA_SCAN_PROC': fixture('proc').path,
        'MAPRISMA_SCAN_SYSTEM_ROOT': home.path,
        'OPENAI_API_KEY': 'fixture-only-key',
      },
    );
    service = DictationService(
      core.identity,
      core.settings,
      core.desktop,
      core.i18n,
      core.reads,
      microphone: () => mic = _Input(),
    );
  });
  tearDown(() {
    service.dispose();
    core.dispose();
    home.deleteSync(recursive: true);
  });
  void select(String engine) =>
      core.settings.saveOwn({'dictation_engine': engine});
  test('Windows microphone capability probe does not start recording', () {
    expect(windowsMicrophoneAvailable(), isA<bool>());
    expect(core.dictation.snapshot()['recording'], false);
  });
  test(
    'Windows pins the loopback speech server and sends a literal model name',
    () async {
      select('local');
      void server(String port) {
        writePrivateFixture(fixture('proc/101/comm').path, 'llama-server');
        writePrivateFixture(
          fixture('proc/101/cmdline').path,
          [
            'llama-server',
            '--host',
            '127.0.0.1',
            '--port',
            port,
            '-m',
            '@whisper-small.gguf',
          ].join('\x00'),
        );
      }

      server('18089');
      expect(service.snapshot()['active_label'], contains('18089'));
      await service.startAsync();
      server('18091');
      expect(service.snapshot()['active_label'], contains('18091'));
      expect((await service.stopAsync())['text'], 'Fixture speech');
      final args = fixture('args').readAsLinesSync();
      expect(args, contains('http://127.0.0.1:18089/v1/audio/transcriptions'));
      expect(
        args,
        containsAllInOrder(['--form-string', 'model=@whisper-small']),
      );
      expect(mic.closed, isTrue);
    },
  );
  test(
    'Windows Whisper filters partial and LLM files, selects the model and releases audio',
    () async {
      select('whisper');
      helper.copySync(fixture('whisper-cli.exe').path);
      final models = Directory(
        p.join(core.identity.dataDir, 'whisper', 'models'),
      )..createSync(recursive: true);
      for (final name in [
        'ggml-base.bin',
        'ggml-large-v3-turbo-q5_0.bin',
        'ggml-small.bin.part',
        'ggml-alpaca-7b-q4_0.bin',
      ]) {
        File(p.join(models.path, name)).writeAsStringSync('model');
      }
      expect(service.snapshot()['whisper']['models'], hasLength(2));
      service.run({
        'action': 'select_whisper_model',
        'target': 'ggml-base.bin',
      });
      await service.startAsync();
      final stopping = service.stopAsync();
      await expectLater(service.startAsync(), throwsA(isA<ServiceError>()));
      final result = await stopping;
      expect(result['text'], 'Fixture speech');
      expect(result['elapsed_ms'], isNonNegative);
      expect(mic.closed, isTrue);
      final args = fixture('args').readAsLinesSync();
      expect(args, contains(p.join(models.path, 'ggml-base.bin')));
      expect(File(args[args.indexOf('-f') + 1]).existsSync(), isFalse);
      await service.startAsync();
      await service.stopAsync({'cancel': true});
      expect(mic.closed, isTrue);
      await service.startAsync();
      service.dispose();
      expect(mic.closed, isTrue);
    },
  );
  test(
    'Windows online dictation keeps authorization off the command line',
    () async {
      select('online');
      expect(service.snapshot()['omarchy']['supported'], isFalse);
      await service.startAsync();
      expect((await service.stopAsync())['text'], 'Fixture speech');
      expect(
        fixture('args').readAsStringSync(),
        isNot(contains('fixture-only-key')),
      );
      expect(
        fixture('input').readAsStringSync(),
        contains('Authorization: Bearer fixture-only-key'),
      );
    },
  );
}
