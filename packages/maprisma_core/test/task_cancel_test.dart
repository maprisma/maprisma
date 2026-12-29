import 'dart:io';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:test/test.dart';

/// tasks.cancel stops the worker, as flutter_tasks does; a commit is never
/// cancelled. It once only answered with the state, the worker went on.
void main() {
  late Directory home;
  late ServerSocket listener;
  late CoreTasks tasks;
  setUp(() async {
    home = Directory.systemTemp.createTempSync('task-cancel');
    listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final script = File('${home.path}/worker.dart')
      ..writeAsStringSync('''
import 'dart:io';
Future<void> main() async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, ${listener.port});
  await socket.drain<void>();
}
''');
    tasks = CoreTasks([Platform.resolvedExecutable, script.path]);
  });
  tearDown(() async {
    await listener.close();
    home.deleteSync(recursive: true);
  });
  test('cancel ends a running worker and says stopped', () async {
    final connected = listener.first;
    final ident = tasks.startPrivate('mcp.tools', [1])['task'] as String;
    addTearDown(() => tasks.cancel(ident));
    final peer = await connected.timeout(const Duration(seconds: 10));
    addTearDown(peer.destroy);
    final exited = peer.drain<void>();
    expect(tasks.status(ident)['state'], 'running');
    expect(tasks.cancel(ident)['state'], 'stopped');
    await exited.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(tasks.status(ident)['state'], 'stopped');
  });

  test('cancelled while starting: stopped, not failed', () async {
    final ident = tasks.startPrivate('mcp.tools', [1])['task'] as String;
    expect(tasks.cancel(ident)['state'], 'stopped');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(tasks.status(ident)['state'], 'stopped');
  });
}
