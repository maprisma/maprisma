import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/src/features/acp_permissions.dart';
import 'package:maprisma_core/src/features/ai_project_center.dart';
import 'package:maprisma_core/src/features/project_ipc.dart';
import 'package:maprisma_core/src/features/project_supervisor.dart';
import 'package:maprisma_core/src/features/projects_mcp.dart';
import 'package:maprisma_core/src/protocol.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'support/test_link.dart';

final class _FakeInteractiveProcess implements InteractiveProjectProcess {
  _FakeInteractiveProcess();

  final _out = StreamController<String>();
  final _err = StreamController<String>.broadcast();
  final _exit = Completer<int>();
  final _started = Completer<bool>()..complete(true);
  final sent = <Map<String, dynamic>>[];

  void sendAgentMessage(Map<String, dynamic> msg) {
    _out.add('${jsonEncode(msg)}\n');
  }

  @override
  void sendInput(String data) {
    for (final line in LineSplitter.split(data)) {
      if (line.trim().isEmpty) continue;
      final decoded = jsonDecode(line) as Map<String, dynamic>;
      sent.add(decoded);
      final method = decoded['method'];
      final id = decoded['id'];
      if (method == 'initialize') {
        sendAgentMessage({
          'jsonrpc': '2.0',
          'id': id,
          'result': {'protocolVersion': 1},
        });
      } else if (method == 'session/new') {
        sendAgentMessage({
          'jsonrpc': '2.0',
          'id': id,
          'result': {'sessionId': 'sess-1'},
        });
      } else if (method == 'session/prompt') {
        // Trigger a permission prompt for shell command `npm install foo`.
        sendAgentMessage({
          'jsonrpc': '2.0',
          'id': 99,
          'method': 'session/request_permission',
          'params': {
            'sessionId': 'sess-1',
            'toolCall': {
              'toolCallId': 'call-1',
              'kind': 'execute',
              'title': 'Install deps',
              'rawInput': {'command': 'echo ok'},
            },
            'options': [
              {
                'optionId': 'allow-1',
                'name': 'Allow once',
                'kind': 'allow_once',
              },
              {
                'optionId': 'allow-run',
                'name': 'Allow always',
                'kind': 'allow_always',
              },
              {'optionId': 'deny-1', 'name': 'Deny', 'kind': 'reject_once'},
            ],
          },
        });
      }
    }
  }

  void completePromptAfterPermission() {
    final promptReq = sent.lastWhere((m) => m['method'] == 'session/prompt');
    sendAgentMessage({
      'jsonrpc': '2.0',
      'method': 'session/update',
      'params': {
        'sessionId': 'sess-1',
        'update': {
          'sessionUpdate': 'agent_message_chunk',
          'content': {'type': 'text', 'text': 'ACP finished cleanly'},
        },
      },
    });
    sendAgentMessage({
      'jsonrpc': '2.0',
      'id': promptReq['id'],
      'result': {'stopReason': 'end_turn'},
    });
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
    if (!_exit.isCompleted) _exit.complete(0);
    if (!_out.isClosed) await _out.close();
    if (!_err.isClosed) await _err.close();
  }
}

void main() {
  test(
    'resolveConfinedPath blocks symlink escape, .git writes, and credentials',
    () {
      final temp = Directory.systemTemp.createTempSync('acp-confine-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final root = Directory(p.join(temp.path, 'repo'))..createSync();
      final outside = Directory(p.join(temp.path, 'outside'))..createSync();
      File(p.join(outside.path, 'secret.txt')).writeAsStringSync('secret');
      createTestLink(p.join(root.path, 'escape'), outside.path);
      Directory(p.join(root.path, '.git/hooks')).createSync(recursive: true);

      expect(
        resolveConfinedPath(root.path, 'lib/main.dart', write: true),
        p.join(root.resolveSymbolicLinksSync(), 'lib', 'main.dart'),
      );
      expect(
        () => resolveConfinedPath(
          root.path,
          '../outside/secret.txt',
          write: false,
        ),
        throwsA(isA<ServiceError>()),
      );
      expect(
        () => resolveConfinedPath(root.path, 'escape/secret.txt', write: false),
        throwsA(isA<ServiceError>()),
      );
      expect(
        () => resolveConfinedPath(
          root.path,
          '.git/hooks/pre-commit',
          write: true,
        ),
        throwsA(isA<ServiceError>()),
      );
      expect(
        () => resolveConfinedPath(root.path, 'auth.json', write: false),
        throwsA(isA<ServiceError>()),
      );
    },
  );

  test(
    'AcpPermissionBroker enforces roles, allowPush, headless, and allow_for_run',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-broker-');
      addTearDown(() => temp.deleteSync(recursive: true));
      const options = [
        {'optionId': 'allow-once', 'name': 'Once', 'kind': 'allow_once'},
        {'optionId': 'allow-always', 'name': 'Always', 'kind': 'allow_always'},
        {'optionId': 'reject-once', 'name': 'Reject', 'kind': 'reject_once'},
      ];

      final ro = AcpPermissionBroker(
        access: 'read-only',
        role: 'reviewer',
        phase: 'running',
        allowPush: false,
        effectiveCwd: temp.path,
        headless: false,
      );
      final r1 = await ro.evaluate({
        'toolCall': {
          'kind': 'read',
          'locations': [
            {'path': 'lib/a.dart'},
          ],
        },
        'options': options,
      });
      expect(r1.decision, AcpDecision.allowOnce);
      final w1 = await ro.evaluate({
        'toolCall': {
          'kind': 'edit',
          'locations': [
            {'path': 'lib/a.dart'},
          ],
        },
        'options': options,
      });
      expect(w1.decision, AcpDecision.deny);

      final cmdsNoPush = AcpPermissionBroker(
        access: 'project-commands',
        role: 'lead',
        phase: 'running',
        allowPush: false,
        effectiveCwd: temp.path,
        headless: true,
      );
      final pushDenied = await cmdsNoPush.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': 'git push origin main'},
        },
        'options': options,
      });
      expect(pushDenied.decision, AcpDecision.deny);
      expect(pushDenied.reason, 'git_push_disabled');

      final safeCmd = await cmdsNoPush.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': 'dart test'},
        },
        'options': options,
      });
      expect(safeCmd.decision, AcpDecision.allowOnce);

      // Headless blocks non-safe interactive commands deterministically.
      final customDenied = await cmdsNoPush.evaluate({
        'toolCall': {
          'kind': 'execute',
          'name': 'custom_exec',
          'rawInput': {'command': 'curl https://x'},
        },
        'options': options,
      });
      expect(customDenied.decision, AcpDecision.deny);
      expect(customDenied.reason, 'headless_policy_denied');

      // Allow for run caches exact operation + arguments only, and never maps to allow_always.
      var asked = 0;
      final interactive = AcpPermissionBroker(
        access: 'project-edit',
        role: 'lead',
        phase: 'running',
        allowPush: false,
        effectiveCwd: temp.path,
        headless: false,
        onAskUser: (_) async {
          asked++;
          return AcpDecision.allowForRun;
        },
      );
      final ask1 = await interactive.evaluate({
        'toolCall': {
          'toolCallId': 'c1',
          'kind': 'execute',
          'name': 'bash',
          'rawInput': {'command': 'echo 1'},
        },
        'options': options,
      });
      final ask1Repeat = await interactive.evaluate({
        'toolCall': {
          'toolCallId': 'c2',
          'kind': 'execute',
          'name': 'bash',
          'rawInput': {'command': 'echo 1'},
        },
        'options': options,
      });
      final ask2 = await interactive.evaluate({
        'toolCall': {
          'toolCallId': 'c3',
          'kind': 'execute',
          'name': 'bash',
          'rawInput': {'command': 'echo 2'},
        },
        'options': options,
      });
      expect(ask1.decision, AcpDecision.allowForRun);
      expect(ask1.response['outcome'], {
        'outcome': 'selected',
        'optionId': 'allow-once',
      });
      expect(ask1Repeat.decision, AcpDecision.allowForRun);
      expect(ask2.decision, AcpDecision.allowForRun);
      expect(asked, 2);

      // If an agent offers only allow_always (no allow_once), never auto-select allow_always.
      final alwaysOnly = await interactive.evaluate({
        'toolCall': {
          'kind': 'read',
          'locations': [
            {'path': 'lib/a.dart'},
          ],
        },
        'options': const [
          {
            'optionId': 'allow-always',
            'name': 'Always',
            'kind': 'allow_always',
          },
        ],
      });
      expect(alwaysOnly.response['outcome'], {'outcome': 'cancelled'});
    },
  );

  test(
    'AiProjectCenterPlugin enforces acp_project_ready, board readiness, member settings, and headless runs',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-gate-test-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final dataDir = Directory(p.join(temp.path, 'data'))..createSync();
      final repoDir = Directory(p.join(temp.path, 'repo'))..createSync();

      // 1. acp_ready without acp_project_ready is refused for managed ACP runs.
      final gatedPlugin = AiProjectCenterPlugin(
        dataDir.path,
        agentProfiles: () => [
          {
            'id': 'gemini',
            'name': 'Gemini CLI',
            'installed': true,
            'project_supported': false,
            'acp_supported': true,
            'acp_ready': true,
            'acp_project_ready': false,
            'acp_argv': ['gemini', '--acp'],
            'access_modes': ['read-only', 'project-edit', 'project-commands'],
          },
        ],
      );
      final gatedDraft =
          (await gatedPlugin.call('save', {
                'title': 'Gated ACP',
                'brief': 'Must fail when acp_project_ready is false',
                'path': repoDir.path,
                'plan': 'Step 1',
                'team': [
                  {
                    'agent': 'gemini',
                    'role': 'lead',
                    'access': 'project-edit',
                    'transport': 'acp',
                  },
                ],
              }))['project']
              as Map<String, dynamic>;
      await expectLater(
        gatedPlugin.call('review', {
          'id': gatedDraft['id'],
          'revision': gatedDraft['revision'],
          'approved': true,
        }),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_agent_unavailable',
          ),
        ),
      );
      await gatedPlugin.shutdown();

      // 2. When acp_project_ready is true, incompatible member/project settings are refused for transport: acp.
      final dataDir2 = Directory(p.join(temp.path, 'data2'))..createSync();
      final fake = _FakeInteractiveProcess();
      final settingsPlugin = AiProjectCenterPlugin(
        dataDir2.path,
        agentProfiles: () => [
          {
            'id': 'gemini',
            'name': 'Gemini CLI',
            'installed': true,
            'project_supported': true,
            'acp_only': true,
            'acp_supported': true,
            'acp_ready': true,
            'acp_project_ready': true,
            'acp_protocol_version': 1,
            'acp_argv': ['gemini', '--acp'],
            'models': ['gemini-2.5-pro'],
            'access_modes': ['read-only', 'project-edit', 'project-commands'],
          },
        ],
        acpRunner: (argv, cwd, env, lock, mayLaunch) async => fake,
      );
      addTearDown(() async => settingsPlugin.shutdown());

      final modelDraft =
          (await settingsPlugin.call('save', {
                'title': 'Model over ACP',
                'brief': 'Model not forwarded over ACP',
                'path': repoDir.path,
                'plan': 'Step 1',
                'team': [
                  {
                    'agent': 'gemini',
                    'role': 'lead',
                    'access': 'project-edit',
                    'transport': 'acp',
                    'model': 'gemini-2.5-pro',
                  },
                ],
              }))['project']
              as Map<String, dynamic>;
      await expectLater(
        settingsPlugin.call('review', {
          'id': modelDraft['id'],
          'revision': modelDraft['revision'],
          'approved': true,
        }),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_model_unsupported',
          ),
        ),
      );

      // 3. Headless run (MCP/IPC) denies interactive permission escalations immediately.
      final savedHeadless =
          (await settingsPlugin.call('save', {
                'title': 'Headless ACP',
                'brief': 'Deny escalation when headless',
                'path': repoDir.path,
                'plan': 'Step 1',
                'team': [
                  {
                    'agent': 'gemini',
                    'role': 'lead',
                    'access': 'project-edit',
                    'transport': 'acp',
                  },
                ],
              }))['project']
              as Map<String, dynamic>;
      final approvedHeadless =
          (await settingsPlugin.call('review', {
                'id': savedHeadless['id'],
                'revision': savedHeadless['revision'],
                'approved': true,
              }))['project']
              as Map<String, dynamic>;
      await settingsPlugin.call('run', {
        'id': approvedHeadless['id'],
        'revision': approvedHeadless['revision'],
      }, headless: true);
      for (var i = 0; i < 40; i++) {
        if (fake.sent.any((m) => m['id'] == 99)) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final headlessReply = fake.sent.firstWhere((m) => m['id'] == 99);
      expect(headlessReply['result']['outcome'], {
        'outcome': 'selected',
        'optionId': 'deny-1',
      });
      fake.completePromptAfterPermission();
    },
  );

  test(
    'AiProjectCenterPlugin runs ACP assignment with live permission_reply and keeps permission_reply host-only',
    () async {
      expect(projectIpcOperations, isNot(contains('permission_reply')));
      expect(
        projectsMcpTools.any((t) => '${t['name']}'.contains('permission')),
        isFalse,
      );

      final temp = Directory.systemTemp.createTempSync('acp-plugin-e2e-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final dataDir = Directory(p.join(temp.path, 'data'))..createSync();
      final repoDir = Directory(p.join(temp.path, 'repo'))..createSync();
      final fake = _FakeInteractiveProcess();

      final plugin = AiProjectCenterPlugin(
        dataDir.path,
        agentProfiles: () => [
          {
            'id': 'gemini',
            'name': 'Gemini CLI',
            'installed': true,
            'project_supported': true,
            'acp_only': true,
            'acp_supported': true,
            'acp_ready': true,
            'acp_project_ready': true,
            'acp_protocol_version': 1,
            'acp_argv': ['gemini', '--acp'],
            'access_modes': ['read-only', 'project-edit', 'project-commands'],
          },
        ],
        acpRunner: (argv, cwd, env, lock, mayLaunch) async {
          expect(mayLaunch(), isTrue);
          return fake;
        },
      );
      addTearDown(() async => plugin.shutdown());

      final saved =
          (await plugin.call('save', {
                'title': 'ACP test',
                'brief': 'Run with live permission',
                'path': repoDir.path,
                'plan': 'Step 1',
                'team': [
                  {'agent': 'gemini', 'role': 'lead', 'access': 'project-edit'},
                ],
              }))['project']
              as Map<String, dynamic>;

      final approved =
          (await plugin.call('review', {
                'id': saved['id'],
                'revision': saved['revision'],
                'approved': true,
                'accept_gaps': true,
              }))['project']
              as Map<String, dynamic>;

      // Board readiness reports the approved ACP-only project ready with zero issues before launch.
      final preRunList =
          ((await plugin.call('list', const {}))['projects'] as List)
                  .firstWhere((row) => (row as Map)['id'] == approved['id'])
              as Map;
      expect(preRunList['issues'], isEmpty);
      expect(preRunList['bucket'], 'ready');

      await plugin.call('run', {
        'id': approved['id'],
        'revision': approved['revision'],
      });

      // Wait for `pending_permission` to surface.
      Map<String, dynamic> live = {};
      for (var i = 0; i < 40; i++) {
        live =
            (await plugin.call('get', {'id': approved['id']}))['project']
                as Map<String, dynamic>;
        if (live['pending_permission'] is Map) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(live['pending_permission'], isA<Map>());
      final listed =
          ((await plugin.call('list', const {}))['projects'] as List)
                  .firstWhere((row) => (row as Map)['id'] == approved['id'])
              as Map;
      expect(listed['activity'], 'awaiting_permission');
      expect(listed['bucket'], 'needs_you');

      final permId = (live['pending_permission'] as Map)['id'];
      await plugin.call('permission_reply', {
        'id': approved['id'],
        'permission_id': permId,
        'decision': 'allow_once',
      });

      // Confirm response went back over ACP JSON-RPC, then complete prompt.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final replyFrame = fake.sent.firstWhere((m) => m['id'] == 99);
      expect(replyFrame['result']['outcome'], {
        'outcome': 'selected',
        'optionId': 'allow-1',
      });
      fake.completePromptAfterPermission();

      for (var i = 0; i < 40; i++) {
        live =
            (await plugin.call('get', {'id': approved['id']}))['project']
                as Map<String, dynamic>;
        if (live['status'] == 'completed') break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(live['status'], 'completed');
      expect(live['output'], contains('ACP finished cleanly'));
    },
  );

  test(
    'resolveConfinedPath and AcpPermissionBroker enforce Windows case and escalator rules',
    () async {
      final temp = Directory.systemTemp.createTempSync('acp-case-win-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final root = Directory(p.join(temp.path, 'repo'))..createSync();
      Directory(p.join(root.path, '.GIT')).createSync();
      File(p.join(root.path, '.GIT', 'config')).writeAsStringSync('[core]\n');
      File(p.join(root.path, 'AUTH.JSON')).writeAsStringSync('{}');

      expect(
        () => resolveConfinedPath(root.path, '.GIT/config', write: true),
        throwsA(isA<ServiceError>()),
      );
      expect(
        () => resolveConfinedPath(root.path, 'AUTH.JSON', write: false),
        throwsA(isA<ServiceError>()),
      );
      expect(
        () => resolveConfinedPath(root.path, '.CREDENTIALS.JSON', write: true),
        throwsA(isA<ServiceError>()),
      );

      final broker = AcpPermissionBroker(
        access: 'project-commands',
        role: 'lead',
        phase: 'running',
        allowPush: false,
        effectiveCwd: root.path,
        headless: false,
      );
      const options = [
        {'optionId': 'allow-once', 'name': 'Once', 'kind': 'allow_once'},
        {'optionId': 'reject-once', 'name': 'Reject', 'kind': 'reject_once'},
      ];
      for (final cmd in ['runas /user:Administrator cmd', 'gsudo whoami']) {
        final res = await broker.evaluate({
          'toolCall': {
            'kind': 'execute',
            'rawInput': {'command': cmd},
          },
          'options': options,
        });
        expect(res.decision, AcpDecision.deny);
      }
    },
  );
}
