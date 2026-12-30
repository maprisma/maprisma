import 'dart:io';
import 'dart:convert';

Future<void> main(List<String> args) async {
  final home = Platform.environment['HOME']!;
  File fixture(String name) => File('$home/$name');
  final input = await utf8.decoder.bind(stdin).join();
  if (fixture('reply').existsSync()) {
    fixture('prompts').writeAsStringSync(input, mode: FileMode.append);
    fixture('calls').writeAsStringSync('called\n', mode: FileMode.append);
    stdout.add(fixture('reply').readAsBytesSync());
    return;
  }
  final command = File(
    Platform.resolvedExecutable,
  ).uri.pathSegments.last.split('.').first;
  fixture('$command.args').writeAsStringSync('${args.join('\n')}\n');
  fixture('$command.stdin').writeAsStringSync(input);
  final index = args.indexOf('--output-last-message');
  if (index >= 0) File(args[index + 1]).writeAsStringSync('from the file');
  stdout.write('from stdout');
}
