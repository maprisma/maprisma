import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

Future<void> main(List<String> args) async {
  final home = Platform.environment['HOME']!;
  File fixture(String name) => File('$home/$name');
  final whisper = args.contains('-m');
  final path = whisper
      ? args[args.indexOf('-f') + 1]
      : args.firstWhere((a) => a.startsWith('file=@')).substring(6);
  final wav = File(path).readAsBytesSync();
  final data = ByteData.sublistView(wav);
  if (ascii.decode(wav.take(4).toList()) != 'RIFF' ||
      data.getUint32(24, Endian.little) != 16000 ||
      data.getUint32(40, Endian.little) != wav.length - 44 ||
      wav.length <= 44) {
    exit(3);
  }
  fixture('args').writeAsStringSync(args.join('\n'));
  fixture('input').writeAsStringSync(await utf8.decoder.bind(stdin).join());
  stdout.writeln(
    whisper ? '[BLANK_AUDIO]\nFixture speech' : '{"text":"Fixture speech"}',
  );
}
