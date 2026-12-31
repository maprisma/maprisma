import 'dart:io';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/tuning_temperature.dart';
import 'package:test/test.dart';

void main() {
  test('GPU utilization preserves zero and omits invalid sensor values', () {
    final root = Directory.systemTemp.createTempSync('hwmon');
    addTearDown(() => root.deleteSync(recursive: true));
    final gpu = Directory('${root.path}/hwmon0/device')
      ..createSync(recursive: true);
    File('${gpu.parent.path}/name').writeAsStringSync('amdgpu');
    final busy = File('${gpu.path}/gpu_busy_percent');
    TuningSample sample() => readTuningSensors(root: root.path);
    expect(sample().readings, isEmpty);
    for (final value in ['-1', '101', '1.5', 'unknown', '0x10']) {
      busy.writeAsStringSync(value);
      expect(sample().readings, isEmpty);
    }
    for (final value in [0, 100]) {
      busy.writeAsStringSync('$value\n');
      final result = sample();
      expect(result.readings['gpu_busy_percent'], value);
      expect(result.hot, isFalse);
    }
  }, skip: !Platform.isLinux);

  test('supported sensors use the lower of the cutoff and critical margin', () {
    final root = Directory.systemTemp.createTempSync('hwmon');
    addTearDown(() => root.deleteSync(recursive: true));
    final device = Directory('${root.path}/hwmon0')..createSync();
    final name = File('${device.path}/name')..writeAsStringSync('k10temp');
    final sensor = File('${device.path}/temp1_input')
      ..writeAsStringSync('84999');
    bool hot() => tuningTooHot(root: root.path);
    expect(hot(), isFalse);
    sensor.writeAsStringSync('85000');
    expect(hot(), isTrue);
    name.writeAsStringSync('amdgpu');
    expect(hot(), isFalse);
    sensor.writeAsStringSync('95000');
    expect(hot(), isTrue);
    sensor.writeAsStringSync('80000');
    File('${device.path}/temp1_crit').writeAsStringSync('90000');
    expect(hot(), isTrue);
    name.writeAsStringSync('other');
    expect(hot(), isFalse);
  }, skip: !Platform.isLinux);

  test(
    'overlapping measurements are refused and a hot worker is stopped',
    () async {
      var hot = false;
      final tasks = CoreTasks([
        '/bin/sh',
        '-c',
        'cat >/dev/null; exec sleep 15',
      ], tooHot: () => hot);
      CoreTask start(String op) => tasks.items[tasks.start(op, {})['task']]!;
      final active = start('models.tune');
      expect(start('models.measure').result['refused'], contains('Another'));
      hot = true;
      await active.completion!.timeout(const Duration(seconds: 5));
      expect(active.state, 'done');
      expect(active.result['refused'], contains('Temperature'));
      expect(await active.process!.exitCode, isNot(0));
      final refused = start('models.measure');
      expect(refused.process, isNull);
      expect(refused.result['refused'], contains('Temperature'));
    },
    skip: !Platform.isLinux,
  );
}
