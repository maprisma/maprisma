import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/tuning_monitor.dart';
import 'package:maprisma_core/src/tuning_temperature.dart';
import 'package:test/test.dart';

void main() {
  test('missing sensors and empty history do not invent hardware readings', () {
    final tasks = CoreTasks([], sample: () => readTuningSensors(root: ''));
    expect(tasks.monitor('ollama'), {
      'current': <String, dynamic>{},
      'history': [],
      'state': 'idle',
      'model': '',
    });
    expect(() => tasks.monitor('../../foo'), throwsFormatException);
  });

  group('Linux hardware history', () {
    late Directory root;
    late File record;
    var hot = false;
    var temp = 54.0;
    TuningSample sample() => (
      hot: hot,
      readings: {
        'timestamp': '2026-12-31T12:05:00Z',
        'cpu_c': temp,
        'gpu_busy_percent': 53,
      },
    );
    CoreTasks tasks([String body = 'exec sleep 15']) => CoreTasks(
      ['/bin/sh', '-c', 'cat >/dev/null; $body'],
      stateDir: root.path,
      sample: sample,
    );
    const params = {
      'key': 'ollama',
      'model': '/private/model/qwen:0.5b',
      'prompt': 'not stored',
    };
    setUp(() {
      root = Directory.systemTemp.createTempSync('monitor-');
      record = File('${root.path}/tuning-monitor-ollama.json');
      hot = false;
      temp = 54;
    });
    tearDown(() => root.deleteSync(recursive: true));

    test(
      'hottest temperatures, junction and matching GPU memory and watts',
      () {
        void sensor(int card, String name, Object value) {
          final file = File('${root.path}/hwmon$card/$name');
          file.parent.createSync(recursive: true);
          file.writeAsStringSync('$value\n');
        }

        sensor(0, 'name', 'coretemp');
        sensor(0, 'temp1_input', 60125);
        sensor(0, 'temp2_input', 43444);
        sensor(1, 'name', 'k10temp');
        sensor(1, 'temp1_input', 'invalid');
        sensor(2, 'name', 'amdgpu');
        sensor(2, 'temp1_input', 53000);
        sensor(2, 'temp2_input', 74000);
        sensor(2, 'temp2_label', 'junction');
        sensor(2, 'temp3_input', 78000);
        sensor(2, 'temp3_label', 'mem');
        sensor(2, 'power1_average', 101500000);
        sensor(2, 'power1_input', 200000000);
        sensor(2, 'device/mem_info_vram_total', 9999999999);
        sensor(2, 'device/mem_info_vram_used', 76776);
        sensor(2, 'device/gpu_busy_percent', 81);
        sensor(3, 'name', 'amdgpu');
        sensor(3, 'temp1_input', 60000);
        sensor(3, 'power1_input', 30000000);
        sensor(3, 'device/mem_info_vram_total', 9999);
        sensor(3, 'device/mem_info_vram_used', 1234);
        sensor(3, 'device/gpu_busy_percent', 99);
        final reading = readTuningSensors(root: root.path);
        expect(reading.hot, isFalse);
        expect(
          DateTime.parse(reading.readings.remove('timestamp')).isUtc,
          isTrue,
        );
        expect(reading.readings, {
          'cpu_c': 60.125,
          'gpu_c': 60,
          'gpu_busy_percent': 81,
          'vram_c': 78,
          'hotspot_c': 74,
          'power_w': 101.5,
          'vram_total': 9999999999,
          'vram_used': 76776,
        });
        sensor(2, 'temp3_input', 96000);
        expect(readTuningSensors(root: root.path).hot, isTrue);
        sensor(2, 'temp3_input', 78000);
        // Power is not borrowed from the integrated GPU.
        sensor(2, 'power1_average', 'unavailable');
        sensor(2, 'device/gpu_busy_percent', 'unavailable');
        sensor(2, 'power1_input', 36000000);
        sensor(3, 'temp1_input', 96000);
        final changed = readTuningSensors(root: root.path);
        expect(changed.hot, isTrue);
        expect(changed.readings['power_w'], 36);
        expect(changed.readings, isNot(contains('gpu_busy_percent')));
        sensor(2, 'power1_input', 'unavailable');
        expect(
          readTuningSensors(root: root.path).readings,
          isNot(contains('power_w')),
        );
      },
    );

    test(
      'active checkpoints survive interruptions and ordinary cancellation',
      () async {
        final owner = tasks();
        final id = owner.start('models.measure', params)['task'] as String;
        addTearDown(() => owner.cancel(id));
        expect(owner.monitor('ollama')['state'], 'running');
        final recovered = tasks().monitor('ollama');
        expect(recovered['state'], 'interrupted');
        expect(recovered['model'], 'qwen:0.5b');
        expect(recovered['history'], hasLength(1));
        expect(recovered['history'].single['gpu_busy_percent'], 53);
        expect(record.statSync().mode & 0x1ff, 0x180);
        expect(record.readAsStringSync(), isNot(contains('/private/')));
        expect(record.readAsStringSync(), isNot(contains('not stored')));
        expect(tasks().monitor('strata')['history'], isEmpty);
        final other =
            owner.start('models.measure', {...params, 'model': 'other'})['task']
                as String;
        expect(owner.items[other]!.result, contains('refused'));
        expect(owner.monitor('ollama')['model'], 'qwen:0.5b');
        temp = 65;
        owner.cancel(id);
        await owner.items[id]!.completion!.timeout(const Duration(seconds: 5));
        final stopped = tasks().monitor('ollama');
        expect(stopped['state'], 'stopped');
        expect(stopped['history'].last['cpu_c'], 65);
      },
    );

    test(
      'termination records the thermal reading and skips further load',
      () async {
        final owner = tasks();
        final id =
            owner.start('models.tune', {
                  'key': 'llamacpp',
                  'models': ['a', 'b'],
                })['task']
                as String;
        addTearDown(() => owner.cancel(id));
        hot = true;
        temp = 90;
        await owner.items[id]!.completion!.timeout(const Duration(seconds: 5));
        temp = 60;
        final data = tasks().monitor('llamacpp');
        expect(data['state'], 'thermal');
        expect(data['history'].last['cpu_c'], 90);
        expect(data['current']['cpu_c'], 60);
        expect(data['model'], '');
        final refused = owner.start('models.measure', params)['task'] as String;
        expect(owner.items[refused]!.process, isNull);
        expect(tasks().monitor('ollama')['state'], 'thermal');
      },
    );

    test('completed, refused and failed jobs remain distinguishable', () async {
      for (final state in ['done', 'refused', 'failed']) {
        final msg = jsonEncode({
          'type': 'result',
          'result': {if (state == 'refused') 'refused': 'unavailable'},
        });
        final owner = tasks(state == 'failed' ? 'exit 1' : "echo '$msg'");
        final id = owner.start('models.measure', params)['task'] as String;
        await owner.items[id]!.completion!.timeout(const Duration(seconds: 5));
        expect(tasks().monitor('ollama')['state'], state);
      }
    });

    test('tuning reports worker measurements before preview filtering', () async {
      for (final (measured, skipped, state) in [
        (false, true, 'skipped'),
        (true, true, 'partial'),
        (true, false, 'done'),
      ]) {
        final msg = jsonEncode({
          'type': 'result',
          'result': {
            'models': [
              if (measured) {'name': 'big'},
            ],
            'skipped': [
              if (skipped) {'name': 'missing'},
            ],
          },
        });
        final owner = tasks("echo '$msg'");
        final id =
            owner.start(
                  'models.tune',
                  {
                    'key': 'llamacpp',
                    'models': [if (measured) 'big', if (skipped) 'missing'],
                  },
                  (result) => {
                    // A preview can preserve the current settings even after a
                    // successful measurement and omit the model from its edits.
                    'models': [],
                    'skipped': [...result['models'], ...result['skipped']],
                  },
                )['task']
                as String;
        await owner.items[id]!.completion!.timeout(const Duration(seconds: 5));
        expect(owner.status(id)['state'], 'done');
        expect(owner.monitor('llamacpp')['state'], state);
        expect(tasks().monitor('llamacpp')['state'], state);
      }
    });

    test('checkpoints and memory are bounded for long-running trials', () {
      final monitor = TuningMonitor(stateDir: root.path, sample: sample);
      monitor.begin('ollama', 'qwen');
      for (var i = 0; i < 9; i++) {
        monitor.sampleNow();
      }
      expect(tasks().monitor('ollama')['history'], hasLength(10));
      final long = TuningMonitor(sample: sample);
      long.begin('ollama', 'qwen');
      for (var i = 0; i < TuningMonitor.maxSamples + 5; i++) {
        long.sampleNow();
      }
      long.finish('done');
      expect(
        long.snapshot('ollama')['history'],
        hasLength(TuningMonitor.maxSamples),
      );
    });

    test('links and malformed records never leak file contents', () {
      final target = File('${root.path}/private')
        ..writeAsStringSync(
          jsonEncode({'state': 'done', 'model': 'private', 'history': []}),
        );
      Link(record.path).createSync(target.path);
      expect(tasks().monitor('ollama')['state'], 'idle');
      final monitor = TuningMonitor(stateDir: root.path, sample: sample);
      monitor.begin('ollama', 'model');
      monitor.finish('done');
      expect(target.readAsStringSync(), contains('private'));
      record.writeAsStringSync('{');
      expect(tasks().monitor('ollama')['state'], 'idle');
      record.writeAsStringSync(
        jsonEncode({
          'state': 'done',
          'model': 'model',
          'history': [
            {
              'timestamp': '2026-12-31T12:00:00Z',
              'cpu_c': 'bad',
              'gpu_busy_percent': 101,
              'private': 'bad',
            },
          ],
        }),
      );
      expect(jsonEncode(tasks().monitor('ollama')), isNot(contains('bad')));
      expect(
        tasks().monitor('ollama')['history'].single,
        isNot(contains('gpu_busy_percent')),
      );
    });
  }, skip: !Platform.isLinux);
}
