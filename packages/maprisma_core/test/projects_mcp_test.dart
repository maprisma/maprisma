import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/src/features/ai_project_center.dart';
import 'package:maprisma_core/src/features/projects_mcp.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/features/portable_posix.dart';
import 'package:path/path.dart' as p;
import 'package:maprisma_core/src/protocol.dart';
import 'package:test/test.dart';

const _entry = 'bin/maprisma-core.dart';

final class _FakeProcess implements ProjectProcess {
  final _output = StreamController<String>();
  final _exit = Completer<int>();
  final _started = Completer<bool>()..complete(true);
  bool stopped = false;

  @override
  Stream<String> get output => _output.stream;
  @override
  Future<int> get exitCode => _exit.future;
  @override
  Future<bool> get started => _started.future;

  Future<void> finish(String text, [int code = 0]) async {
    if (_exit.isCompleted) return;
    if (text.isNotEmpty) _output.add(text);
    await _output.close();
    _exit.complete(code);
  }

  @override
  Future<void> stop() async {
    stopped = true;
    await finish('', 143);
  }
}

Map<String, dynamic> _decodeToolPayload(Map<String, Object?> reply) {
  final result = reply['result'] as Map<String, Object?>;
  final content = result['content'] as List;
  final text = (content.single as Map)['text'] as String;
  return jsonDecode(text) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> _rpc(
  Process process,
  StreamIterator<String> lines,
  Object? id,
  String method, [
  Map<String, dynamic>? params,
]) async {
  process.stdin.writeln(
    jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': ?params,
    }),
  );
  expect(await lines.moveNext().timeout(const Duration(seconds: 20)), isTrue);
  final reply = jsonDecode(lines.current) as Map<String, dynamic>;
  expect(reply['id'], id);
  return reply;
}

void main() {
  group('parseProjectsMcpArgs', () {
    test('accepts default and --data-dir forms, rejects bad arguments', () {
      expect(parseProjectsMcpArgs(['projects-mcp']), isNull);
      expect(
        parseProjectsMcpArgs(['projects-mcp', '--data-dir', '/tmp/a/..']),
        p.normalize(p.absolute('/tmp')),
      );
      expect(
        parseProjectsMcpArgs(['projects-mcp', '--data-dir=/tmp/store']),
        p.normalize(p.absolute('/tmp/store')),
      );
      expect(
        () => parseProjectsMcpArgs(['projects-mcp', '--data-dir']),
        throwsFormatException,
      );
      expect(
        () => parseProjectsMcpArgs(['projects-mcp', '--data-dir=']),
        throwsFormatException,
      );
      expect(
        () => parseProjectsMcpArgs([
          'projects-mcp',
          '--data-dir',
          '/tmp/a',
          '--data-dir',
          '/tmp/b',
        ]),
        throwsFormatException,
      );
      expect(
        () => parseProjectsMcpArgs(['projects-mcp', '--unknown']),
        throwsFormatException,
      );
      expect(
        () =>
            parseProjectsMcpArgs(['projects-mcp', '--data-dir', '/tmp/a\x00']),
        throwsFormatException,
      );
    });
  });

  group('projectsMcpReply protocol hygiene', () {
    Future<Map<String, dynamic>> noop(
      String op,
      Map<String, dynamic> params, {
      bool refresh = false,
    }) async => {};

    test(
      'handles initialize, ping, notifications, and invalid frames',
      () async {
        expect(
          await projectsMcpReply({
            'jsonrpc': '2.0',
            'method': 'notifications/initialized',
          }, noop),
          isNull,
        );
        final badVersion = await projectsMcpReply({
          'jsonrpc': '1.0',
          'id': 1,
        }, noop);
        expect((badVersion!['error'] as Map)['code'], -32600);
        final badId = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': 'x' * 300,
          'method': 'ping',
        }, noop);
        expect((badId!['error'] as Map)['code'], -32600);
        final nullId = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': null,
          'method': 'ping',
        }, noop);
        expect((nullId!['error'] as Map)['code'], -32600);
        final noMethod = await projectsMcpReply({'jsonrpc': '2.0'}, noop);
        expect((noMethod!['error'] as Map)['code'], -32600);
        final unknownProp = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': 8,
          'method': 'tools/call',
          'params': {
            'name': 'projects_list',
            'arguments': {'extra': true},
          },
        }, noop);
        expect((unknownProp!['result'] as Map)['isError'], isTrue);
        expect(_decodeToolPayload(unknownProp)['code'], 'invalid_request');
        final nestedDenied = await projectsMcpReply(
          {
            'jsonrpc': '2.0',
            'id': 9,
            'method': 'tools/call',
            'params': {
              'name': 'projects_run',
              'arguments': {'id': 'p1', 'revision': 1},
            },
          },
          noop,
          environment: const {'MAPRISMA_PROJECT_MANAGED': '1'},
        );
        expect((nestedDenied!['result'] as Map)['isError'], isTrue);
        expect(
          _decodeToolPayload(nestedDenied)['code'],
          'project_nested_mcp_refused',
        );
        final nestedReadOk = await projectsMcpReply(
          {
            'jsonrpc': '2.0',
            'id': 10,
            'method': 'tools/call',
            'params': {'name': 'projects_list', 'arguments': {}},
          },
          noop,
          environment: const {'MAPRISMA_PROJECT_MANAGED': '1'},
        );
        expect((nestedReadOk!['result'] as Map)['isError'], isFalse);
        final init = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
        }, noop);
        expect((init!['result'] as Map)['capabilities'], {
          'tools': <String, Object?>{},
        });
        final ping = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': 'p1',
          'method': 'ping',
        }, noop);
        expect(ping!['result'], isEmpty);
        final listed = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/list',
        }, noop);
        final names = [
          for (final t in (listed!['result'] as Map)['tools'] as List)
            (t as Map)['name'],
        ];
        expect(
          names,
          containsAll([
            'projects_profiles',
            'projects_summary',
            'projects_list',
            'projects_get',
            'projects_save',
            'projects_move',
            'projects_set_importance',
            'projects_set_schedule',
            'projects_delete',
            'projects_review',
            'projects_setup',
            'projects_setup_apply',
            'projects_plan',
            'projects_run',
            'projects_continue',
            'projects_pause',
            'projects_message',
            'projects_message_drop',
            'projects_wait',
            'projects_diff',
            'projects_logs',
            'projects_rework',
          ]),
        );
        expect(names, isNot(contains('projects_accept')));
        final badTool = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': {'name': 'no_such_tool', 'arguments': {}},
        }, noop);
        expect((badTool!['error'] as Map)['code'], -32602);
        final badMethod = await projectsMcpReply({
          'jsonrpc': '2.0',
          'id': 4,
          'method': 'resources/list',
        }, noop);
        expect((badMethod!['error'] as Map)['code'], -32601);
      },
    );

    test(
      'wraps project_center_busy with helpful hint and stays alive',
      () async {
        final reply = await projectsMcpReply(
          {
            'jsonrpc': '2.0',
            'id': 9,
            'method': 'tools/call',
            'params': {'name': 'projects_list', 'arguments': {}},
          },
          (op, params, {bool refresh = false}) async {
            throw ServiceError('project_center_busy');
          },
        );
        expect((reply!['result'] as Map)['isError'], isTrue);
        final payload = _decodeToolPayload(reply);
        expect(payload['code'], 'project_center_busy');
        expect(payload['message'], contains('Close it'));
        expect(payload['message'], isNot(contains('--data-dir')));
      },
    );

    test('validates projects_wait parameters', () async {
      final badTimeout = await projectsMcpReply({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'projects_wait',
          'arguments': {'id': 'p1', 'timeout_seconds': 999},
        },
      }, noop);
      expect((badTimeout!['result'] as Map)['isError'], isTrue);
      expect(_decodeToolPayload(badTimeout)['code'], 'invalid_request');
    });
  });

  group('projectsMcpReply full lifecycle against AiProjectCenterPlugin', () {
    late Directory temp;
    late String workspace;
    late List<Map<String, dynamic>> profiles;
    late List<_FakeProcess> processes;
    late AiProjectCenterPlugin plugin;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('maprisma-projects-mcp-');
      workspace = '${temp.path}/workspace';
      Directory(workspace).createSync();
      Directory('$workspace/.git').createSync();
      processes = [];
      profiles = [
        {
          'id': 'fixture',
          'name': 'Fixture Agent',
          'installed': true,
          'stdin': true,
          'plan_argv': ['/fixture/agent', 'plan'],
          'run_argv': ['/fixture/agent', 'run'],
          'run_commands_argv': [
            '/fixture/agent',
            'commands',
            '--add-dir',
            '.git',
          ],
          'access_modes': ['read-only', 'project-edit', 'project-commands'],
          'capabilities': {
            'read-only': {
              'edit': false,
              'shell': false,
              'network': false,
              'outside_project': false,
              'git_commit': false,
              'git_push': false,
            },
            'project-edit': {
              'edit': true,
              'shell': false,
              'network': false,
              'outside_project': false,
              'git_commit': false,
              'git_push': false,
            },
            'project-commands': {
              'edit': true,
              'shell': true,
              'network': false,
              'outside_project': false,
              'git_commit': true,
              'git_push': false,
            },
          },
        },
      ];
      plugin = AiProjectCenterPlugin(
        '${temp.path}/data',
        agentProfiles: () => profiles,
        runner: (argv, cwd, env, input, lock, mayLaunch) async {
          if (!mayLaunch()) throw ServiceError('project_launch_withdrawn');
          final proc = _FakeProcess();
          processes.add(proc);
          return proc;
        },
      );
    });

    tearDown(() async {
      await plugin.shutdown();
      temp.deleteSync(recursive: true);
    });

    Future<Map<String, Object?>> callTool(
      String name, [
      Map<String, dynamic> args = const {},
    ]) async {
      final reply = await projectsMcpReply(
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': name, 'arguments': args},
        },
        (op, params, {bool refresh = false}) {
          if (refresh) plugin.discoveryGeneration++;
          return plugin.call(op, params);
        },
        pollInterval: const Duration(milliseconds: 20),
      );
      return reply!;
    }

    test(
      'save, list, plan, wait, review with gaps, run, message, pause, delete',
      () async {
        final profReply = await callTool('projects_profiles', {
          'refresh': true,
        });
        expect((profReply['result'] as Map)['isError'], isFalse);
        expect(_decodeToolPayload(profReply)['profiles'], hasLength(1));

        final created =
            _decodeToolPayload(
                  await callTool('projects_save', {
                    'title': 'MCP Test',
                    'brief': 'Build and commit changes',
                    'path': workspace,
                    'team': [
                      {
                        'agent': 'fixture',
                        'role': 'lead',
                        'access': 'project-edit',
                      },
                    ],
                  }),
                )['project']
                as Map<String, dynamic>;
        final id = created['id'] as String;

        final listed = _decodeToolPayload(await callTool('projects_list'));
        expect((listed['projects'] as List).single['id'], id);

        final imp =
            _decodeToolPayload(
                  await callTool('projects_set_importance', {
                    'id': id,
                    'importance': 'high',
                  }),
                )['project']
                as Map<String, dynamic>;
        expect(imp['importance'], 'high');

        // Plan and wait until settled.
        await callTool('projects_plan', {
          'id': id,
          'revision': created['revision'],
        });
        while (processes.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final waitingPlan = callTool('projects_wait', {
          'id': id,
          'timeout_seconds': 5,
        });
        await processes.last.finish(
          '1. Edit\n2. Commit\n```needs\nedit\ncommit\n```',
        );
        final settledPlan = _decodeToolPayload(await waitingPlan);
        expect(settledPlan['settled'], isTrue);
        final planned = settledPlan['project'] as Map<String, dynamic>;
        expect(planned['status'], 'awaiting_review');
        expect(
          [for (final g in planned['access_gaps'] as List) g['need']],
          ['commit'],
        );

        // Approving without accept_gaps fails with project_access_gaps.
        final denied = await callTool('projects_review', {
          'id': id,
          'revision': planned['revision'],
          'approved': true,
        });
        expect((denied['result'] as Map)['isError'], isTrue);
        expect(_decodeToolPayload(denied)['code'], 'project_access_gaps');

        // Approving with accept_gaps succeeds.
        final approved =
            _decodeToolPayload(
                  await callTool('projects_review', {
                    'id': id,
                    'revision': planned['revision'],
                    'approved': true,
                    'accept_gaps': true,
                  }),
                )['project']
                as Map<String, dynamic>;
        expect(approved['status'], 'ready');

        // Updating without passing plan must preserve the existing plan and approval.
        final updated =
            _decodeToolPayload(
                  await callTool('projects_save', {
                    'id': id,
                    'revision': approved['revision'],
                    'title': 'MCP Test Renamed',
                    'brief': 'Build and commit changes',
                    'path': workspace,
                    'team': [
                      {
                        'agent': 'fixture',
                        'role': 'lead',
                        'access': 'project-edit',
                      },
                    ],
                  }),
                )['project']
                as Map<String, dynamic>;
        expect(updated['plan'], contains('```needs'));
        expect(updated['status'], 'ready');

        // Run, queue & drop a message, then finish with partial not_done.
        final running =
            _decodeToolPayload(
                  await callTool('projects_run', {
                    'id': id,
                    'revision': updated['revision'],
                  }),
                )['project']
                as Map<String, dynamic>;
        while (processes.length < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final msgSent = _decodeToolPayload(
          await callTool('projects_message', {
            'id': id,
            'run_id': running['run_id'],
            'text': 'Check edge case',
            'mode': 'queue',
          }),
        );
        final msgId = (msgSent['message'] as Map)['id'] as String;
        final afterDrop = _decodeToolPayload(
          await callTool('projects_message_drop', {
            'id': id,
            'message_id': msgId,
          }),
        );
        expect((afterDrop['project'] as Map)['messages_queued'], 0);

        final waitingRun = callTool('projects_wait', {
          'id': id,
          'timeout_seconds': 5,
        });
        await processes.last.finish('Done edits.\n```not_done\n```');
        final settledRun = _decodeToolPayload(await waitingRun);
        expect(settledRun['settled'], isTrue);
        final done = settledRun['project'] as Map<String, dynamic>;
        expect(done['status'], 'completed');
        expect(done['partial'], isTrue);

        // Save with require_acceptance: true, run, verify awaiting_acceptance -> logs -> rework -> accept -> diff.
        final gated =
            _decodeToolPayload(
                  await callTool('projects_save', {
                    'id': id,
                    'revision': done['revision'],
                    'title': 'MCP Test Renamed',
                    'brief': 'Build and commit changes',
                    'path': workspace,
                    'team': [
                      {
                        'agent': 'fixture',
                        'role': 'lead',
                        'access': 'project-edit',
                      },
                    ],
                    'require_acceptance': true,
                  }),
                )['project']
                as Map<String, dynamic>;
        final reapproved =
            _decodeToolPayload(
                  await callTool('projects_review', {
                    'id': id,
                    'revision': gated['revision'],
                    'approved': true,
                    'accept_gaps': true,
                  }),
                )['project']
                as Map<String, dynamic>;
        final runGated = await callTool('projects_run', {
          'id': id,
          'revision': reapproved['revision'],
        });
        expect((runGated['result'] as Map)['isError'], isFalse);
        while (processes.length < 3) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final waitAccept = callTool('projects_wait', {
          'id': id,
          'timeout_seconds': 5,
        });
        await processes.last.finish('First implementation.');
        final awaiting =
            _decodeToolPayload(await waitAccept)['project']
                as Map<String, dynamic>;
        expect(awaiting['status'], 'awaiting_acceptance');

        final logs = _decodeToolPayload(
          await callTool('projects_logs', {'id': id}),
        );
        expect(logs['files'], isNotEmpty);

        final diff = _decodeToolPayload(
          await callTool('projects_diff', {'id': id}),
        );
        expect(diff['is_git_repo'], isA<bool>());

        // Host-only acceptance gate cannot be bypassed via MCP.
        final deniedAccept = await callTool('projects_accept', {
          'id': id,
          'revision': awaiting['revision'],
        });
        expect(deniedAccept['error'], isNotNull);

        // Rework can be requested over MCP, then only the host accepts completion.
        final reworked =
            _decodeToolPayload(
                  await callTool('projects_rework', {
                    'id': id,
                    'revision': awaiting['revision'],
                    'feedback': 'Polish test coverage',
                  }),
                )['project']
                as Map<String, dynamic>;
        expect(reworked['status'], 'running');
        while (processes.length < 4) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final waitRework = callTool('projects_wait', {
          'id': id,
          'timeout_seconds': 5,
        });
        await processes.last.finish('Polished tests.');
        final awaitingAgain =
            _decodeToolPayload(await waitRework)['project']
                as Map<String, dynamic>;
        expect(awaitingAgain['status'], 'awaiting_acceptance');

        final accepted =
            (await plugin.call('accept', {
                  'id': id,
                  'revision': awaitingAgain['revision'],
                }))['project']
                as Map<String, dynamic>;
        expect(accepted['status'], 'completed');

        // Delete cleanly.
        final deleted = _decodeToolPayload(
          await callTool('projects_delete', {
            'id': id,
            'revision': accepted['revision'],
          }),
        );
        expect(deleted['deleted'], isTrue);
      },
    );

    test(
      'projects_wait supports immediate cancellation via cancelToken',
      () async {
        final token = ProjectsMcpCancel();
        final waitFuture = projectsMcpReply(
          {
            'jsonrpc': '2.0',
            'id': 42,
            'method': 'tools/call',
            'params': {
              'name': 'projects_wait',
              'arguments': {'id': 'p1', 'timeout_seconds': 30},
            },
          },
          (op, params, {bool refresh = false}) async => {
            'project': {
              'id': 'p1',
              'status': 'running',
              'processes_stopping': false,
            },
          },
          pollInterval: const Duration(milliseconds: 50),
          cancelToken: token,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        token.cancel();
        final reply = await waitFuture.timeout(const Duration(seconds: 2));
        final payload = _decodeToolPayload(reply!);
        expect(payload['settled'], isFalse);
        expect(payload['cancelled'], isTrue);
      },
    );
  });

  group('maprisma-core projects-mcp stdio subprocess', () {
    test(
      'initializes, lists tools, creates/reads/deletes project with --data-dir, handles busy lock',
      () async {
        final home = Directory.systemTemp.createTempSync(
          'maprisma-pmcp-stdio-',
        );
        final runtime = Directory('${home.path}/runtime')..createSync();
        final dataDir = Directory('${home.path}/custom-data')..createSync();
        final workspace = Directory('${home.path}/workspace')..createSync();
        addTearDown(() => home.deleteSync(recursive: true));

        final env = {
          'HOME': home.path,
          'XDG_RUNTIME_DIR': runtime.path,
          if (Platform.isWindows)
            'SYSTEMROOT': Platform.environment['SYSTEMROOT']!,
          'PATH': '/nonexistent',
        };
        final process = await Process.start(
          Platform.resolvedExecutable,
          [_entry, 'projects-mcp', '--data-dir', dataDir.path],
          environment: env,
          includeParentEnvironment: false,
        );
        final lines = StreamIterator(
          process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );
        final errors = process.stderr.transform(utf8.decoder).join();
        addTearDown(() async {
          await process.stdin.close();
          await lines.cancel();
          expect(
            await process.exitCode.timeout(const Duration(seconds: 10)),
            0,
            reason: await errors,
          );
        });

        final init = await _rpc(process, lines, 1, 'initialize');
        expect(
          (init['result'] as Map)['serverInfo']['name'],
          'Maprisma Projects',
        );

        // Notification produces no output; next ping gets id 2.
        process.stdin.writeln(
          jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
        );
        final ping = await _rpc(process, lines, 2, 'ping');
        expect(ping['result'], isEmpty);

        final listed = await _rpc(process, lines, 3, 'tools/call', {
          'name': 'projects_list',
          'arguments': {},
        });
        expect((listed['result'] as Map)['isError'], isFalse);
        final emptyList = _decodeToolPayload(listed.cast<String, Object?>());
        expect(emptyList['projects'], isEmpty);

        // Malformed JSON returns Parse error (-32700) without killing the server.
        process.stdin.writeln('not json');
        expect(
          await lines.moveNext().timeout(const Duration(seconds: 5)),
          isTrue,
        );
        final parseErr = jsonDecode(lines.current) as Map<String, dynamic>;
        expect((parseErr['error'] as Map)['code'], -32700);

        // Create, fetch, and delete a project inside --data-dir.
        final saved = await _rpc(process, lines, 4, 'tools/call', {
          'name': 'projects_save',
          'arguments': {
            'title': 'Stdio Project',
            'brief': 'Test stdio MCP',
            'path': workspace.path,
            'team': [
              {'agent': 'claude', 'role': 'lead', 'access': 'project-edit'},
            ],
          },
        });
        expect((saved['result'] as Map)['isError'], isFalse);
        final proj =
            _decodeToolPayload(saved.cast<String, Object?>())['project']
                as Map<String, dynamic>;
        expect(
          Directory('${dataDir.path}/ai-project-center').existsSync(),
          isTrue,
        );

        // A second projects-mcp against the same --data-dir seamlessly coexists over IPC.
        final second = await Process.start(
          Platform.resolvedExecutable,
          [_entry, 'projects-mcp', '--data-dir', dataDir.path],
          environment: env,
          includeParentEnvironment: false,
        );
        final lines2 = StreamIterator(
          second.stdout.transform(utf8.decoder).transform(const LineSplitter()),
        );
        try {
          final init2 = await _rpc(second, lines2, 1, 'initialize');
          expect(init2['result'], isNotNull);
          final sharedList = await _rpc(second, lines2, 2, 'tools/call', {
            'name': 'projects_list',
            'arguments': {},
          });
          expect((sharedList['result'] as Map)['isError'], isFalse);
          final sharedPayload = _decodeToolPayload(
            sharedList.cast<String, Object?>(),
          );
          expect((sharedPayload['projects'] as List).single['id'], proj['id']);
        } finally {
          await second.stdin.close();
          await lines2.cancel();
          expect(await second.exitCode.timeout(const Duration(seconds: 10)), 0);
        }

        // If the directory flock is held WITHOUT IPC, projects-mcp returns project_center_busy.
        final lockedDir = Directory('${home.path}/locked-data')..createSync();
        final io = Platform.isLinux ? Posix() : PortablePosix();
        final centerFd = io.privateDirectory(
          '${lockedDir.path}/ai-project-center',
        );
        expect(io.tryFlock(centerFd, shared: false), isTrue);
        final busyProc = await Process.start(
          Platform.resolvedExecutable,
          [_entry, 'projects-mcp', '--data-dir', lockedDir.path],
          environment: env,
          includeParentEnvironment: false,
        );
        final lines3 = StreamIterator(
          busyProc.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );
        try {
          await _rpc(busyProc, lines3, 1, 'initialize');
          final busy = await _rpc(busyProc, lines3, 2, 'tools/call', {
            'name': 'projects_list',
            'arguments': {},
          });
          expect((busy['result'] as Map)['isError'], isTrue);
          expect(
            _decodeToolPayload(busy.cast<String, Object?>())['code'],
            'project_center_busy',
          );
        } finally {
          io.close(centerFd);
          await busyProc.stdin.close();
          await lines3.cancel();
          expect(
            await busyProc.exitCode.timeout(const Duration(seconds: 10)),
            0,
          );
        }

        final deleted = await _rpc(process, lines, 5, 'tools/call', {
          'name': 'projects_delete',
          'arguments': {'id': proj['id'], 'revision': proj['revision']},
        });
        expect(
          _decodeToolPayload(deleted.cast<String, Object?>())['deleted'],
          isTrue,
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
