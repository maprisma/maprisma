import 'dart:io';
import 'package:maprisma_core/src/private_probe.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  test('a malformed reply is a probe failure', () async {
    final child = await Process.start('/bin/sh', [
      '-c',
      'read line; echo malformed',
    ]);
    expect(await collectProbe(child, {}, (_) {}, null), {'refused': 'probe'});
  });
  for (final reason in ['thermal', 'capacity', 'sensors']) {
    test('a partial JSON reply preserves a $reason stop', () async {
      final child = await Process.start('/bin/sh', [
        '-c',
        'read line; echo 0.1; printf "{"; exec sleep 15',
      ]);
      var started = false;
      final result = await collectProbe(child, {}, (value) {
        started = value == .1;
      }, () => started ? reason : null);
      expect(result, {'refused': reason});
      expect(await child.exitCode, isNot(0));
    });
  }
}
