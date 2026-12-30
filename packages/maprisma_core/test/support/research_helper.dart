import 'dart:io';

// Compiled in a Windows test directory, so no command shell interprets the
// research arguments and the helper receives the prompt unchanged on stdin.
Future<void> main(List<String> arguments) async {
  final home = File(Platform.resolvedExecutable).parent;
  await stdin.pipe(File('${home.path}/prompt').openWrite());
  File('${home.path}/args').writeAsStringSync('${arguments.join('\n')}\n');
  stdout.add(File('${home.path}/reply').readAsBytesSync());
}
