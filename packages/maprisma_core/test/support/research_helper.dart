import 'dart:convert';
import 'dart:io';

// Compiled under the command name used by each Windows provider fixture.
Future<void> main(List<String> arguments) async {
  final executable = File(Platform.resolvedExecutable);
  File fixture(String name) => File('${executable.parent.path}/$name');
  if (executable.uri.pathSegments.last == 'worker.exe') {
    final bytes = await stdin.expand((chunk) => chunk).toList();
    final header = bytes.indexOf(10);
    final length = bytes.indexOf(10, header + 1);
    jsonDecode(utf8.decode(bytes.sublist(0, header)));
    final size = int.parse(ascii.decode(bytes.sublist(header + 1, length)));
    fixture(
      'captured.json',
    ).writeAsBytesSync(bytes.sublist(length + 1, length + 1 + size));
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
    await stdin.pipe(fixture('prompts').openWrite(mode: FileMode.append));
    fixture('calls').writeAsStringSync('call\n', mode: FileMode.append);
    final first = fixture('first');
    final reply = first.existsSync() ? 'proposal' : 'decision';
    first.createSync();
    stdout.add(fixture(reply).readAsBytesSync());
    return;
  }
  await stdin.pipe(fixture('prompt').openWrite());
  fixture('args').writeAsStringSync('${arguments.join('\n')}\n');
  stdout.add(fixture('reply').readAsBytesSync());
}
