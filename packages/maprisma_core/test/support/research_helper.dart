import 'dart:convert';
import 'dart:io';

// Compiled under the command name used by each Windows provider fixture.
Future<void> main(List<String> arguments) async {
  final executable = File(Platform.resolvedExecutable);
  File fixture(String name) => File('${executable.parent.path}/$name');
  if (executable.uri.pathSegments.last == 'worker.exe') {
    jsonDecode(stdin.readLineSync()!);
    final size = int.parse(stdin.readLineSync()!);
    final bytes = List.generate(size, (_) {
      final byte = stdin.readByteSync();
      if (byte < 0) throw StateError('Short request body');
      return byte;
    });
    fixture('captured.json').writeAsBytesSync(bytes);
    stdout.writeln(
      jsonEncode({
        'type': 'result',
        'result': {
          'status': 'answer',
          'summary': 'Fixture answer',
          'helper': 'claude',
          'local': false,
        },
      }),
    );
    return;
  }
  if (fixture('decision').existsSync()) {
    final multi = fixture('proposal').existsSync();
    await stdin.pipe(
      multi
          ? fixture('prompts').openWrite(mode: FileMode.append)
          : fixture('prompt').openWrite(),
    );
    fixture('calls').writeAsStringSync('call\n', mode: FileMode.append);
    final first = fixture('first');
    final reply = multi && first.existsSync() ? 'proposal' : 'decision';
    if (multi) first.createSync();
    stdout.add(fixture(reply).readAsBytesSync());
    return;
  }
  await stdin.pipe(fixture('prompt').openWrite());
  fixture('args').writeAsStringSync('${arguments.join('\n')}\n');
  stdout.add(fixture('reply').readAsBytesSync());
}
