import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/src/features/acp_client.dart';
import 'package:maprisma_core/src/features/acp_permissions.dart';
import 'package:maprisma_core/src/features/project_supervisor.dart';
import 'package:maprisma_core/src/protocol.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'support/test_link.dart';

final class _MockAcpProcess implements InteractiveProjectProcess {
  _MockAcpProcess({this.onFrame});

  final void Function(Map<String, dynamic> msg, _MockAcpProcess proc)? onFrame;
  final _out = StreamController<String>();
  final _err = StreamController<String>.broadcast();
  final _exit = Completer<int>();
  final _started = Completer<bool>()..complete(true);
  final sent = <Map<String, dynamic>>[];
  bool stopped = false;

  void emitLine(String line) => _out.add('$line\n');
  void emitJson(Map<String, dynamic> msg) => emitLine(jsonEncode(msg));

  @override
  void sendInput(String data) {
    for (final line in LineSplitter.split(data)) {
      if (line.trim().isEmpty) continue;
      final decoded = jsonDecode(line) as Map<String, dynamic>;
      sent.add(decoded);
      onFrame?.call(decoded, this);
    }
  }

  @override
  void closeInput() {}

  @override
  Stream<String> get output => _out.stream;

  @override
  Stream<String> get stderr => _err.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  Future<bool> get started => _started.future;

  @override
  Future<void> stop({Duration wait = const Duration(seconds: 4)}) async {
    stopped = true;
    if (!_exit.isCompleted) _exit.complete(0);
    if (!_out.isClosed) await _out.close();
    if (!_err.isClosed) await _err.close();
  }
}

void main() {
  test(
    'AcpClientSession handles initialize, session/new, prompt, fs/* confinement, and usage',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-client-test-');
      addTearDown(() => temp.deleteSync(recursive: true));
      File(p.join(temp.path, 'hello.txt')).writeAsStringSync('world');

      final receivedUsage = <int>[];
      final progress = <String>[];
      final outBuf = StringBuffer();

      final proc = _MockAcpProcess(
        onFrame: (msg, proc) {
          final method = msg['method'];
          final id = msg['id'];
          if (method == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'protocolVersion': 1},
            });
          } else if (method == 'session/new') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'sessionId': 's-1'},
            });
          } else if (method == 'session/prompt') {
            // Test fs/read_text_file inside root, fs/read_text_file escape, and fs/write_text_file.
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': 10,
              'method': 'fs/read_text_file',
              'params': {'sessionId': 's-1', 'path': 'hello.txt'},
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': 11,
              'method': 'fs/read_text_file',
              'params': {'sessionId': 's-1', 'path': '../etc/passwd'},
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': 12,
              'method': 'fs/write_text_file',
              'params': {
                'sessionId': 's-1',
                'path': 'sub/out.txt',
                'content': 'written',
              },
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'method': 'session/update',
              'params': {
                'sessionId': 's-1',
                'update': {
                  'sessionUpdate': 'tool_call',
                  'title': 'Edit sub/out.txt',
                  'status': 'in_progress',
                },
              },
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'method': 'session/update',
              'params': {
                'sessionId': 's-1',
                'update': {
                  'sessionUpdate': 'agent_message_chunk',
                  'content': {'type': 'text', 'text': 'All done'},
                },
              },
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'stopReason': 'end_turn',
                'model': 'claude-sonnet-4-5',
                'usage': {'input_tokens': 100, 'output_tokens': 25},
              },
            });
          }
        },
      );

      final session = AcpClientSession(
        process: proc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'project-edit',
          role: 'lead',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
        onOutput: outBuf.write,
        onProgress: progress.add,
        onUsage: (u) => receivedUsage.add(u.input + u.output),
      );

      final code = await session.run('Build it');
      expect(code, 0);
      expect(outBuf.toString(), 'All done');
      expect(progress, ['Edit sub/out.txt (in_progress)']);
      expect(receivedUsage, [125]);
      expect(
        File(p.join(temp.path, 'sub/out.txt')).readAsStringSync(),
        'written',
      );
      expect(
        proc.sent.firstWhere((m) => m['id'] == 10)['result']['content'],
        'world',
      );
      expect(proc.sent.firstWhere((m) => m['id'] == 11)['error'], isA<Map>());
    },
  );

  test(
    'AcpClientSession rejects frames exceeding 1 MiB and sends session/cancel',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-frame-test-');
      addTearDown(() => temp.deleteSync(recursive: true));

      final proc = _MockAcpProcess(
        onFrame: (msg, proc) {
          if (msg['method'] == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'protocolVersion': 1},
            });
          } else if (msg['method'] == 'session/new') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'sessionId': 's-big'},
            });
          } else if (msg['method'] == 'session/prompt') {
            proc.emitLine('x' * (acpMaxFrameBytes + 32));
          }
        },
      );

      final session = AcpClientSession(
        process: proc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );

      await expectLater(
        session.run('Hello'),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'acp_frame_too_large',
          ),
        ),
      );
      expect(proc.stopped, isTrue);
    },
  );

  test(
    'AcpClientSession.cancel transmits session/cancel notification and stops process',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-cancel-test-');
      addTearDown(() => temp.deleteSync(recursive: true));

      final proc = _MockAcpProcess(
        onFrame: (msg, proc) {
          if (msg['method'] == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'protocolVersion': 1},
            });
          } else if (msg['method'] == 'session/new') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'sessionId': 's-cancel'},
            });
          }
        },
      );
      final session = AcpClientSession(
        process: proc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );

      final runExpectation = expectLater(
        session.run('Wait'),
        throwsA(isA<ServiceError>()),
      );
      for (var i = 0; i < 30; i++) {
        if (proc.sent.any((m) => m['method'] == 'session/prompt')) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await session.cancel();
      await runExpectation;
      expect(proc.sent.any((m) => m['method'] == 'session/cancel'), isTrue);
      expect(proc.stopped, isTrue);
    },
  );

  test(
    'AcpClientSession refuses hard-linked and symlinked files cleanly',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-link-test-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final rootDir = Directory(p.join(temp.path, 'ws'))..createSync();
      final other = Directory(p.join(temp.path, 'other'))..createSync();
      final outside = File(p.join(other.path, 'secret.txt'))
        ..writeAsStringSync('outside-secret');
      final hardLinkPath = p.join(rootDir.path, 'hard.txt');
      if (Platform.isWindows) {
        createTestLink(hardLinkPath, outside.path, file: true);
      } else {
        expect(Process.runSync('ln', [outside.path, hardLinkPath]).exitCode, 0);
      }
      final symPath = p.join(rootDir.path, 'sym.txt');
      createTestLink(symPath, other.path);
      final hugeFile = File(p.join(rootDir.path, 'huge.txt'))
        ..writeAsBytesSync(List<int>.filled(acpMaxFileReadBytes + 16, 65));

      final proc = _MockAcpProcess(
        onFrame: (msg, proc) {
          final method = msg['method'];
          final id = msg['id'];
          if (method == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'protocolVersion': 1},
            });
          } else if (method == 'session/new') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'sessionId': 's-link'},
            });
          } else if (method == 'session/prompt') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': 20,
              'method': 'fs/read_text_file',
              'params': {'sessionId': 's-link', 'path': 'hard.txt'},
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': 21,
              'method': 'fs/write_text_file',
              'params': {
                'sessionId': 's-link',
                'path': 'hard.txt',
                'content': 'pwn',
              },
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': 22,
              'method': 'fs/read_text_file',
              'params': {'sessionId': 's-link', 'path': 'sym.txt/secret.txt'},
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': 23,
              'method': 'fs/read_text_file',
              'params': {'sessionId': 's-link', 'path': 'huge.txt'},
            });
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'stopReason': 'end_turn'},
            });
          }
        },
      );

      final session = AcpClientSession(
        process: proc,
        effectiveCwd: rootDir.path,
        broker: AcpPermissionBroker(
          access: 'project-edit',
          role: 'lead',
          phase: 'running',
          allowPush: false,
          effectiveCwd: rootDir.path,
          headless: true,
        ),
      );
      expect(await session.run('Check confinement'), 0);
      for (final id in const [20, 21, 22, 23]) {
        expect(proc.sent.firstWhere((m) => m['id'] == id)['error'], isA<Map>());
      }
      expect(outside.readAsStringSync(), 'outside-secret');
      expect(hugeFile.existsSync(), isTrue);
    },
  );

  test(
    'AcpClientSession times out during handshake and never invokes onPromptSent',
    () async {
      final temp = Directory.systemTemp.createTempSync(
        'acp-handshake-timeout-',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final proc = _MockAcpProcess();
      var promptSent = false;

      final session = AcpClientSession(
        process: proc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );

      await expectLater(
        session.run(
          'Hang on initialize',
          timeout: const Duration(milliseconds: 50),
          onPromptSent: () => promptSent = true,
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(promptSent, isFalse);
      expect(proc.stopped, isTrue);
    },
  );

  test(
    'AcpClientSession handles incomplete stopReason, null id, and protocol mismatch',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-proto-test-');
      addTearDown(() => temp.deleteSync(recursive: true));

      // 1. max_tokens -> fails instead of returning 0.
      final maxTokProc = _MockAcpProcess(
        onFrame: (msg, proc) {
          if (msg['method'] == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'protocolVersion': 1},
            });
          } else if (msg['method'] == 'session/new') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'sessionId': 's-mt'},
            });
          } else if (msg['method'] == 'session/prompt') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'stopReason': 'max_tokens'},
            });
          }
        },
      );
      final maxTokSession = AcpClientSession(
        process: maxTokProc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );
      await expectLater(
        maxTokSession.run('Cut off'),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_agent_failed',
          ),
        ),
      );

      // 2. stopReason: cancelled -> returns -1.
      final cancelledProc = _MockAcpProcess(
        onFrame: (msg, proc) {
          if (msg['method'] == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'protocolVersion': 1},
            });
          } else if (msg['method'] == 'session/new') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'sessionId': 's-c'},
            });
          } else if (msg['method'] == 'session/prompt') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'stopReason': 'cancelled'},
            });
          }
        },
      );
      final cancelledSession = AcpClientSession(
        process: cancelledProc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );
      expect(await cancelledSession.run('Cancelled'), -1);

      // 3. Request with id: null -> fails cleanly with acp_protocol_error.
      final nullIdProc = _MockAcpProcess(
        onFrame: (msg, proc) {
          if (msg['method'] == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': null,
              'method': 'fs/read_text_file',
              'params': {'path': 'a'},
            });
          }
        },
      );
      final nullIdSession = AcpClientSession(
        process: nullIdProc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );
      await expectLater(
        nullIdSession.run('Malformed request'),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'acp_protocol_error',
          ),
        ),
      );
      expect(nullIdProc.stopped, isTrue);

      // 4. Protocol version mismatch in initialize -> acp_unsupported_protocol.
      final mismatchProc = _MockAcpProcess(
        onFrame: (msg, proc) {
          if (msg['method'] == 'initialize') {
            proc.emitJson({
              'jsonrpc': '2.0',
              'id': msg['id'],
              'result': {'protocolVersion': 99},
            });
          }
        },
      );
      final mismatchSession = AcpClientSession(
        process: mismatchProc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );
      await expectLater(
        mismatchSession.run('Mismatch'),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'acp_unsupported_protocol',
          ),
        ),
      );
      expect(mismatchProc.stopped, isTrue);
    },
  );

  test(
    'AcpClientSession gates pre-session writes, wrong sessionId, and concurrent permissions',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-gate-');
      addTearDown(() => temp.deleteSync(recursive: true));
      File(p.join(temp.path, 'note.txt')).writeAsStringSync('hello');

      final errorsSeen = <Map<String, dynamic>>[];
      late _MockAcpProcess proc;
      proc = _MockAcpProcess(
        onFrame: (msg, p_) {
          if (msg.containsKey('error') && msg['id'] != null) {
            errorsSeen.add(msg);
            return;
          }
          switch (msg['method']) {
            case 'initialize':
              // Pre-session write before session/new must fail with -32600.
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': 201,
                'method': 'fs/write_text_file',
                'params': {'path': 'bad.txt', 'content': 'nope'},
              });
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {'protocolVersion': 1},
              });
            case 'session/new':
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {'sessionId': 'sess-real'},
              });
            case 'session/prompt':
              // Omitted sessionId -> -32602.
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': 205,
                'method': 'fs/read_text_file',
                'params': {'path': 'note.txt'},
              });
              // Wrong sessionId -> -32602.
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': 202,
                'method': 'fs/read_text_file',
                'params': {'sessionId': 'sess-other', 'path': 'note.txt'},
              });
              // Two overlapping permission requests -> second fails -32000.
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': 203,
                'method': 'session/request_permission',
                'params': {
                  'sessionId': 'sess-real',
                  'toolCall': {
                    'kind': 'execute',
                    'name': 'bash',
                    'rawInput': {'command': 'echo 1'},
                  },
                  'options': [
                    {
                      'optionId': 'allow-1',
                      'name': 'Allow',
                      'kind': 'allow_once',
                    },
                    {
                      'optionId': 'deny-1',
                      'name': 'Deny',
                      'kind': 'reject_once',
                    },
                  ],
                },
              });
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': 204,
                'method': 'session/request_permission',
                'params': {
                  'sessionId': 'sess-real',
                  'toolCall': {
                    'kind': 'execute',
                    'name': 'bash',
                    'rawInput': {'command': 'echo 2'},
                  },
                  'options': [
                    {
                      'optionId': 'allow-1',
                      'name': 'Allow',
                      'kind': 'allow_once',
                    },
                  ],
                },
              });
          }
        },
      );

      final firstPrompted = Completer<void>();
      final releaseFirst = Completer<AcpDecision>();
      var calls = 0;
      final session = AcpClientSession(
        process: proc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'project-edit',
          role: 'lead',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: false,
          onAskUser: (req) async {
            calls++;
            if (!firstPrompted.isCompleted) firstPrompted.complete();
            return releaseFirst.future;
          },
        ),
      );

      final runFuture = session.run('Test gates');
      await firstPrompted.future;
      for (var i = 0; i < 40 && errorsSeen.length < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(calls, 1);
      final byId = {for (final e in errorsSeen) e['id']: e['error']['code']};
      expect(byId[201], -32600);
      expect(byId[205], -32602);
      expect(byId[202], -32602);
      expect(byId[204], -32000);

      releaseFirst.complete(AcpDecision.deny);
      for (var i = 0; i < 40; i++) {
        if (proc.sent.any((m) => m['id'] == 203)) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final promptId = proc.sent.firstWhere(
        (m) => m['method'] == 'session/prompt',
      )['id'];
      // Send prompt result and immediately in the same chunk send a trailing request -> -32600.
      proc.emitLine(
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': promptId,
          'result': {'stopReason': 'end_turn'},
        })}\n'
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': 206,
          'method': 'fs/read_text_file',
          'params': {'sessionId': 'sess-real', 'path': 'note.txt'},
        })}',
      );
      expect(await runFuture, 0);
      final afterById = {
        for (final e in errorsSeen) e['id']: e['error']['code'],
      };
      expect(afterById[206], -32600);

      // Fatal id: null frame closes _onChunk synchronously; trailing fs/read_text_file in same chunk is ignored.
      late _MockAcpProcess fatalProc;
      fatalProc = _MockAcpProcess(
        onFrame: (msg, p_) {
          switch (msg['method']) {
            case 'initialize':
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {'protocolVersion': 1},
              });
            case 'session/new':
              p_.emitJson({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {'sessionId': 'sess-fatal'},
              });
            case 'session/prompt':
              p_.emitLine(
                '${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': null,
                  'method': 'fs/read_text_file',
                  'params': {'sessionId': 'sess-fatal', 'path': 'note.txt'},
                })}\n'
                '${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': 301,
                  'method': 'fs/read_text_file',
                  'params': {'sessionId': 'sess-fatal', 'path': 'note.txt'},
                })}',
              );
          }
        },
      );
      final fatalSession = AcpClientSession(
        process: fatalProc,
        effectiveCwd: temp.path,
        broker: AcpPermissionBroker(
          access: 'read-only',
          role: 'reviewer',
          phase: 'running',
          allowPush: false,
          effectiveCwd: temp.path,
          headless: true,
        ),
      );
      await expectLater(
        fatalSession.run('Fatal chunk'),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'acp_protocol_error',
          ),
        ),
      );
      expect(fatalProc.sent.any((m) => m['id'] == 301), isFalse);
    },
  );
}
