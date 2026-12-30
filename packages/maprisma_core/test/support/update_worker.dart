import 'dart:io';

void main() {
  stdin.readLineSync();
  stdout.writeln(
    '{"type":"result","result":{"updates":[{"kind":"agent","key":"pi","name":"Pi","current":"1","available":"2"}]}}',
  );
}
