import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' show sha256;
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/adapters.dart' show Adapter;
import 'package:maprisma_core/src/llm_tuning.dart' show askTuning;
import 'package:maprisma_core/src/local_helper.dart';
import 'package:maprisma_core/src/local_server.dart';
import 'package:maprisma_core/src/provider_scans.dart' show addressPort;
import 'package:maprisma_core/src/smart_card.dart' show smartAgent;
import 'package:test/test.dart';

// The local helper is a model server on this computer that Maprisma asks
// itself (2.2.8, as AI Agents Map 2.4.0): no agent program is started for
// it, a request goes only to 127.0.0.1:<port>, and only after the socket
// that accepted this very connection was found to be this account's own.
// No helper is promised to keep data on this PC: every one names its
// server, and the activity log goes to a helper only with the user's
// consent for that very server, port and model.
void main() {
  const gb = 1024 * 1024 * 1024;
  Map rt(String key, String name, String address, List<String> models) => {
    'key': key,
    'name': name,
    'installed': true,
    'address': address,
    'models': models,
  };
  String digest(List<Object> parts) =>
      'local-server-v3:${sha256.convert(utf8.encode(jsonEncode(parts)))}';

  test('addressPort rejects bare IPv6 literals and invalid ports', () {
    expect(addressPort('::1'), isNull);
    expect(addressPort('[::1]:11434'), 11434);
    expect(addressPort('http://127.0.0.1:8080/v1'), 8080);
    expect(addressPort('127.0.0.1'), isNull);
    expect(addressPort('127.0.0.1:0'), isNull);
    expect(addressPort('127.0.0.1:99999'), isNull);
  });

  group('candidates are model servers only', () {
    final runtimes = [
      rt('ollama', 'Ollama', '127.0.0.1:11434', [
        'qwen3:30b',
        'gpt-oss:120b-cloud',
        'kimi-k2:cloud',
        'nomic-embed-text',
      ]),
      rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', [
        'gemma-4-26B',
        'whisper-large-v3',
        'bad name',
      ]),
      // Not on a model-server port the helper asks on.
      rt('vllm', 'vLLM', '127.0.0.1:8000', ['qwen3']),
      // No address: its usual port.
      rt('lmstudio', 'LM Studio', '', ['qwen/qwen3-8b']),
      {
        ...rt('jan', 'Jan', '127.0.0.1:1234', ['x']),
        'installed': false,
      },
    ];

    test('on ports 8080, 11434 and 1234; chat models; Ollama last', () {
      final found = helperCandidates(runtimes, (_, _) => 9 * gb);
      expect(
        [for (final c in found) '${c.runtime}:${c.port}:${c.model}'],
        [
          'llamacpp:8080:gemma-4-26B',
          'lmstudio:1234:qwen/qwen3-8b',
          'ollama:11434:qwen3:30b',
        ],
      );
      expect(helperPorts, {8080, 11434, 1234});
      expect(found.first.name, 'llama.cpp');
      expect(helperLabel(found.last), 'Ollama at 127.0.0.1:11434 · qwen3:30b');
      expect(
        suggestHelper(
          found.where((c) => !helperLast(c)).toList(),
          24 * gb,
        )!.model,
        'gemma-4-26B',
      );
    });

    test('the confirmed one by server, port and model; agent ones void', () {
      final found = helperCandidates(runtimes, (_, _) => 0);
      final key = {'runtime': 'ollama', 'port': 11434, 'model': 'qwen3:30b'};
      expect(chosenHelper(found, key)!.model, 'qwen3:30b');
      expect(chosenHelper(found, {...key, 'port': 8080}), isNull);
      expect(chosenHelper(found, {...key, 'extra': 1}), isNull);
      // The agent helpers of 2.2.7 and before read as Off.
      expect(
        chosenHelper(found, {
          'agent': 'pi',
          'provider': 'ollama-local',
          'model': 'qwen3:30b',
        }),
        isNull,
      );
      expect(helperKey(chosenHelper(found, key)!), key);
    });

    test('the consent id is a digest of server kind, port and model', () {
      const c = (
        runtime: 'ollama',
        name: 'Ollama',
        port: 11434,
        model: 'qwen3:30b',
        size: 0,
      );
      expect(
        helperConsentId('local-helper', c),
        digest(['ollama', 11434, 'qwen3:30b']),
      );
      expect(
        helperConsentId('local-helper', (
          runtime: 'ollama',
          name: 'Ollama',
          port: 8080,
          model: 'qwen3:30b',
          size: 0,
        )),
        isNot(helperConsentId('local-helper', c)),
      );
      expect(helperConsentId('codex'), 'codex');
      expect(localConsentPrefix, 'local-server-v3:');
    });

    test('a worker takes only a helper the app may ask', () {
      final good = {
        'runtime': 'ollama',
        'name': 'Ollama',
        'port': 11434,
        'model': 'qwen3:30b',
      };
      expect(helperFromJson(good)!.port, 11434);
      expect(helperJson(helperFromJson(good)!), good);
      for (final bad in [
        {...good, 'port': 8000},
        {...good, 'port': '11434'},
        {...good, 'model': '--model'},
        {...good, 'model': 'a b'},
        {...good, 'endpoint': 'http://example.com'},
        {...good, 'name': 'x\ny'},
        {'provider': 'ollama-local', 'runtime': 'ollama', 'model': 'm'},
        null,
      ]) {
        expect(helperFromJson(bad), isNull, reason: '$bad');
      }
    });
  });

  // A loopback server of this test process: what reached it, byte for byte.
  Future<(ServerSocket, List<List<int>>)> serve(
    List<int> Function(String request) reply,
  ) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final received = <List<int>>[];
    server.listen((client) {
      final bytes = <int>[];
      received.add(bytes);
      client.listen(
        (chunk) {
          bytes.addAll(chunk);
          final text = latin1.decode(bytes);
          final end = text.indexOf('\r\n\r\n');
          if (end < 0) return;
          final length = int.parse(
            RegExp(r'Content-Length: (\d+)').firstMatch(text)!.group(1)!,
          );
          if (bytes.length >= end + 4 + length) {
            client.add(reply(text));
            client.close();
          }
        },
        onError: (_) {},
        onDone: () => client.destroy(),
      );
    });
    return (server, received);
  }

  List<int> okReply(Map body, {bool chunked = false}) {
    final data = utf8.encode(jsonEncode(body));
    if (!chunked) {
      return latin1.encode(
            'HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n'
            'Content-Length: ${data.length}\r\n\r\n',
          ) +
          data;
    }
    final half = data.length ~/ 2;
    return latin1.encode(
          'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n'
          '${half.toRadixString(16)}\r\n',
        ) +
        data.sublist(0, half) +
        latin1.encode('\r\n${(data.length - half).toRadixString(16)}\r\n') +
        data.sublist(half) +
        latin1.encode('\r\n0\r\n\r\n');
  }

  final answer = {
    'choices': [
      {
        'message': {'content': '<think>hm</think>\n{"answer": 42}'},
      },
    ],
    'usage': {
      'prompt_tokens': 12,
      'completion_tokens': 5,
      'prompt_tokens_details': {'cached_tokens': 2},
    },
  };

  group('the loopback client', () {
    test('a real loopback server of this account answers', () async {
      final (server, received) = await serve((_) => okReply(answer));
      addTearDown(server.close);
      final (code, data) = await loopbackPost(server.port, chatPath, {
        'model': 'm',
      });
      expect(code, 200);
      expect((data as Map)['choices'], isList);
      final request = latin1.decode(received.single);
      expect(request, startsWith('POST /v1/chat/completions HTTP/1.1\r\n'));
      expect(request, contains('Host: 127.0.0.1:${server.port}\r\n'));
      expect(request, contains('Connection: close\r\n'));
      expect(request, contains('Content-Length: 13\r\n'));
      expect(request, endsWith('\r\n\r\n{"model":"m"}'));
    });

    test('a chunked reply is read, a too long one refused', () async {
      final (server, _) = await serve((_) => okReply(answer, chunked: true));
      addTearDown(server.close);
      final (code, data) = await loopbackPost(server.port, chatPath, {});
      expect(code, 200);
      expect(data, answer);
      await expectLater(
        loopbackPost(server.port, chatPath, {}, maxBytes: 64),
        throwsA(isA<LocalServerError>()),
      );
    });

    test('a listener with another owner gets zero bytes', () async {
      final (server, received) = await serve((_) => okReply(answer));
      addTearDown(server.close);
      // The uid seen is not the one that owns the listener; a system uid
      // (a system service) is not enough either.
      for (final uid in [Posix().uid + 4242, 0]) {
        await expectLater(
          loopbackPost(server.port, chatPath, {'secret': 1}, uid: uid),
          throwsA(isA<LocalServerError>()),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received.expand((b) => b), isEmpty);
    });

    // procfs lines (little-endian 127.0.0.1 = 0100007F).
    String row(String local, String remote, String state, int uid) =>
        '   0: $local $remote $state 00000000:00000000 00:00000000 '
        '00000000 $uid 0 1 1 0000000000000000 20 4 30 10 -1';
    String at(int port) =>
        '0100007F:${port.toRadixString(16).toUpperCase().padLeft(4, '0')}';
    const header =
        '  sl  local_address rem_address   st tx_queue rx_queue tr tm->when '
        'retrnsmt   uid  timeout inode';

    test(
      'the accepted side of this very connection decides, before any byte',
      () async {
        final me = Posix().uid;
        final proc = Directory.systemTemp.createTempSync('maprisma-proc-');
        addTearDown(() => proc.deleteSync(recursive: true));
        final (server, received) = await serve((_) => okReply(answer));
        addTearDown(server.close);
        void write(String text) {
          File('${proc.path}/tcp.new').writeAsStringSync(text);
          File('${proc.path}/tcp.new').renameSync('${proc.path}/tcp');
        }

        // The listener is this account's (the first filter passes); the
        // server side of the connection is written into a procfs of the
        // test's own, owned by [owner] (or not at all), once the client's
        // own port shows in the real /proc.
        Future<Object?> attempt(int? owner) async {
          final listen = row(at(server.port), '00000000:0000', '0A', me);
          write('$header\n$listen\n');
          final watcher = Timer.periodic(const Duration(milliseconds: 5), (t) {
            for (final line in File(
              '/proc/net/tcp',
            ).readAsLinesSync().skip(1)) {
              final f = line.trim().split(RegExp(r'\s+'));
              if (f.length > 7 &&
                  f[3] == '01' &&
                  f[2] == at(server.port) &&
                  f[1].startsWith('0100007F:')) {
                if (owner != null) {
                  write(
                    '$header\n$listen\n'
                    '${row(at(server.port), f[1], '01', owner)}\n',
                  );
                }
                t.cancel();
                return;
              }
            }
          });
          try {
            final (code, _) = await loopbackPost(
              server.port,
              chatPath,
              {'secret': 1},
              uid: me,
              procNet: proc.path,
            );
            return code;
          } on LocalServerError catch (e) {
            return e;
          } finally {
            watcher.cancel();
          }
        }

        expect(await attempt(me + 4242), isA<LocalServerError>());
        // A system service is not enough: the owner must be this account.
        expect(await attempt(0), isA<LocalServerError>());
        // No row for this connection: nothing is sent either.
        expect(await attempt(null), isA<LocalServerError>());
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(received.expand((b) => b), isEmpty);
        // Owned by this account: the one request goes out.
        expect(await attempt(me), 200);
        expect(received.where((b) => b.isNotEmpty), hasLength(1));
      },
    );

    test('a cancel ends the request; nothing is retried', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      var connections = 0;
      server.listen((client) {
        connections++;
        client.listen((_) {}, onError: (_) {}); // never answers
      });
      final stop = Completer<void>();
      final asked = loopbackPost(
        server.port,
        chatPath,
        {},
        cancel: stop.future,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      stop.complete();
      await expectLater(
        asked,
        throwsA(
          isA<LocalServerError>().having((e) => e.message, 'm', 'Stopped'),
        ),
      );
      await expectLater(
        loopbackPost(
          server.port,
          chatPath,
          {},
          timeout: const Duration(milliseconds: 300),
        ),
        throwsA(isA<LocalServerError>()),
      );
      expect(connections, 2);
    });
  });

  group('askLocalServer', () {
    const helper = (
      runtime: 'llamacpp',
      name: 'llama.cpp',
      port: 8080,
      model: 'gemma-4-26B',
      size: 0,
    );

    test(
      'one chat request to the helper\'s port; the answer and its tokens',
      () async {
        final calls = <(int, String, Object)>[];
        final (text, usage) = await askLocalServer(
          helper,
          'question\x00',
          post:
              (
                port,
                path,
                body, {
                timeout = helperTimeout,
                cancel,
                uid,
                procNet = '/proc/net',
              }) async {
                calls.add((port, path, body));
                return (200, answer);
              },
        );
        expect(text, '{"answer": 42}');
        expect(usage, (input: 10, cached: 2, output: 5, cost: 0.0));
        expect(calls.single.$1, 8080);
        expect(calls.single.$2, '/v1/chat/completions');
        expect(calls.single.$3, {
          'model': 'gemma-4-26B',
          'stream': false,
          'temperature': 0.2,
          'messages': [
            {'role': 'user', 'content': 'question'},
          ],
        });
      },
    );

    test('an error is reported once; another port sends nothing', () async {
      var calls = 0;
      Future<(int, Object?)> reply(
        int port,
        String path,
        Object body, {
        Duration timeout = helperTimeout,
        Future<void>? cancel,
        int? uid,
        String procNet = '/proc/net',
      }) async {
        calls++;
        return (503, null);
      }

      await expectLater(
        askLocalServer(helper, 'q', post: reply),
        throwsA(isA<LocalServerError>()),
      );
      expect(calls, 1);
      await expectLater(
        askLocalServer(
          (runtime: 'vllm', name: 'vLLM', port: 8000, model: 'm', size: 0),
          'q',
          post: reply,
        ),
        throwsA(isA<LocalServerError>()),
      );
      expect(calls, 1);
    });
  });

  group('no helper path starts a program', () {
    late Directory home;
    late Map<String, String> env;
    late ServerSocket server;
    late List<List<int>> received;
    final helper = {
      'runtime': 'ollama',
      'name': 'Ollama',
      'port': 11434,
      'model': 'qwen3:30b',
    };
    setUp(() async {
      home = Directory.systemTemp.createTempSync('maprisma-helper-run-');
      final bin = Directory('${home.path}/bin')..createSync();
      // Stand-ins that leave a mark when anything starts them.
      for (final name in ['pi', 'setsid', 'ollama', 'llama-server']) {
        final f = File('${bin.path}/$name')
          ..writeAsStringSync(
            '#!/bin/sh\necho "$name \$*" >> "${home.path}/started"\n',
          );
        Process.runSync('chmod', ['+x', f.path]);
      }
      env = {
        'HOME': home.path,
        'PATH': bin.path,
        'XDG_STATE_HOME': '${home.path}/state',
      };
      (server, received) = await serve(
        (request) => okReply({
          'choices': [
            {
              'message': {
                'content': request.contains('suggestions')
                    ? '{"summary": "fine", "suggestions": []}'
                    : 'answered',
              },
            },
          ],
        }),
      );
      // Sent to this test's own loopback server instead of port 11434.
      debugLocalServerPost =
          (
            port,
            path,
            body, {
            timeout = helperTimeout,
            cancel,
            uid,
            procNet = '/proc/net',
          }) {
            expect(port, 11434);
            return loopbackPost(
              server.port,
              path,
              body,
              timeout: timeout,
              cancel: cancel,
            );
          };
    });
    tearDown(() async {
      debugLocalServerPost = null;
      await server.close();
      home.deleteSync(recursive: true);
    });

    test('Ask AI, reports and Provider Configuration (smartAgent)', () async {
      final pi = Adapter.parse(
        'command = "pi"\nname = "Pi"\n[rewrite]\nargv = ["pi", "-p"]\n'
        '[closed]\nbackground = []\n',
      );
      final seen = <HelperCandidate?>[];
      for (final adapter in [null, pi]) {
        final ask = smartAgent(
          {'command': 'local-helper', 'helper': helper},
          adapter,
          env,
          home.path,
          'maprisma',
          beforeRun: seen.add,
        );
        expect(await ask('question'), 'answered');
      }
      expect(seen.map((c) => c?.port), [11434, 11434]);
      expect(received, hasLength(2));
      expect(File('${home.path}/started').existsSync(), isFalse);
      // A helper as 2.2.7 handed it over (agent, provider, endpoint) is
      // refused before anything runs.
      expect(
        () => smartAgent(
          {
            'command': 'pi',
            'helper': {
              'provider': 'ollama-local',
              'runtime': 'ollama',
              'model': 'qwen3:30b',
              'endpoint': 'http://127.0.0.1:11434/v1',
            },
          },
          pi,
          env,
          home.path,
          'maprisma',
        ),
        throwsA(isA<FormatException>()),
      );
      expect(File('${home.path}/started').existsSync(), isFalse);
    });

    test('Performance tips (askTuning)', () async {
      final result = await askTuning(
        {
          'command': 'local-helper',
          'helper': helper,
          'facts': <String, dynamic>{
            'runtime': 'Ollama',
            'gpu': 'none',
            'vram': 0,
            'stacks': <String>[],
            'builds': <String>[],
            'build': '',
            'devices': '',
            'loaded': <String>[],
            'vram_used': 0,
            'models': <Map>[],
            'tuning': <String, List>{},
            'settings': <String, dynamic>{},
          },
        },
        null,
        env,
        home.path,
        'maprisma',
      );
      expect(result['summary'], 'fine');
      expect(received, hasLength(1));
      expect(File('${home.path}/started').existsSync(), isFalse);
    });

    test('the helper code holds no way to start a program', () {
      for (final file in ['local_helper.dart', 'local_server.dart']) {
        final source = File('lib/src/$file').readAsStringSync();
        for (final call in [
          'Process.start',
          'Process.run',
          'runLookUp',
          'boundedOutput',
          'guardBackground',
        ]) {
          expect(source.contains(call), isFalse, reason: '$file: $call');
        }
      }
    });
  });

  group('a confirmed helper on Ollama', () {
    late Directory home;
    late CoreService service;
    late Directory config;
    late Map<String, String> environment;
    final id = digest(['ollama', 11434, 'qwen3:30b']);
    void allowLog() => File('${config.path}/settings.json').writeAsStringSync(
      jsonEncode({
        'ask_ai': {
          'data': {'maprisma.activity_log_online': true},
        },
      }),
    );
    setUp(() {
      home = Directory.systemTemp.createTempSync('maprisma-ollama-helper-');
      final bin = Directory('${home.path}/bin')..createSync();
      for (final name in ['pi', 'ollama']) {
        final f = File('${bin.path}/$name')
          ..writeAsStringSync('#!/bin/sh\necho 1.0.0\n');
        Process.runSync('chmod', ['+x', f.path]);
      }
      Directory(
        '${home.path}/.ollama/models/manifests/registry.ollama.ai/library/qwen3',
      ).createSync(recursive: true);
      File(
        '${home.path}/.ollama/models/manifests/registry.ollama.ai/library/qwen3/30b',
      ).writeAsStringSync('{}');
      // Pi connected to it: no agent is a helper any more.
      Directory('${home.path}/.pi/agent').createSync(recursive: true);
      File('${home.path}/.pi/agent/models.json').writeAsStringSync(
        jsonEncode({
          'providers': {
            'ollama-local': {
              'baseUrl': 'http://127.0.0.1:11434/v1',
              'models': [
                {'id': 'qwen3:30b'},
              ],
            },
          },
        }),
      );
      environment = {
        'HOME': home.path,
        'PATH': bin.path,
        'MAPRISMA_DESKTOP': 'generic',
      };
      SettingsStore(AppIdentity(environment: environment)).update({
        'values': {
          'ai_local_helper': {
            'runtime': 'ollama',
            'port': 11434,
            'model': 'qwen3:30b',
          },
        },
      });
      config = Directory('${home.path}/.config/maprisma-ai')
        ..createSync(recursive: true);
      service = CoreService(environment: environment, migrate: false);
    });
    tearDown(() {
      service.dispose();
      home.deleteSync(recursive: true);
    });

    test('Settings lists only model servers, with their address', () {
      final snapshot = service.dispatch('helper.snapshot', {});
      final candidates = snapshot['candidates'] as List;
      expect(candidates.single['key'], {
        'runtime': 'ollama',
        'port': 11434,
        'model': 'qwen3:30b',
      });
      expect(
        candidates.single['label'],
        'Ollama at 127.0.0.1:11434 · qwen3:30b',
      );
      expect(candidates.single['id'], id);
      expect(snapshot['chosen_id'], id);
      expect(snapshot['chosen_label'], candidates.single['label']);
      expect('$snapshot', isNot(contains('Pi')));
      final helper = service.smartHelpers().first;
      expect(helper['command'], 'local-helper');
      expect(helper['name'], 'Ollama at 127.0.0.1:11434 · qwen3:30b');
    });

    test('an agent helper setting of 2.2.7 reads as Off', () {
      final file = File(AppIdentity(environment: environment).settingsPath);
      final saved = jsonDecode(file.readAsStringSync()) as Map;
      saved['ai_local_helper'] = {
        'agent': 'pi',
        'provider': 'ollama-local',
        'model': 'qwen3:30b',
      };
      file.writeAsStringSync(jsonEncode(saved));
      expect(service.localHelpers().$3, isNull);
      expect(service.dispatch('helper.snapshot', {})['chosen'], isNull);
      expect(
        service.smartHelpers().where((h) => h['command'] == 'local-helper'),
        isEmpty,
      );
      expect(
        () => service.dispatch('settings.update', {
          'values': {
            'ai_local_helper': {
              'agent': 'pi',
              'provider': 'ollama-local',
              'model': 'qwen3:30b',
            },
          },
        }),
        throwsA(anything),
      );
    });

    test('reports need the Ask AI rule and this server\'s consent', () {
      final listed =
          (service.dispatch('reports.helpers', {})['helpers'] as List)
              .where((h) => h['command'] == 'local-helper')
              .single;
      expect(listed['id'], id);
      expect(listed['approved'], false);
      Matcher fails(String code) =>
          throwsA(isA<ServiceError>().having((e) => e.code, 'code', code));
      void generate() =>
          service.dispatch('reports.generate', {'helper': 'local-helper'});
      expect(generate, fails('online_blocked'));
      allowLog();
      expect(generate, fails('helper_not_approved'));
      // Approvals of the agent helpers before 2.2.8 are void, and so is
      // one of another port.
      String old(List<Object> parts) =>
          'local-helper-v2:${sha256.convert(utf8.encode(jsonEncode(parts)))}';
      service.dispatch('settings.update', {
        'values': {
          'ai_report_helpers': [
            'local-helper:pi:ollama-local:ollama:127.0.0.1:11434:qwen3:30b',
            old([
              'pi',
              '${home.path}/.pi/agent',
              'ollama-local',
              'http://127.0.0.1:11434/v1',
              'qwen3:30b',
            ]),
            digest(['ollama', 8080, 'qwen3:30b']),
          ],
        },
      });
      expect(generate, fails('helper_not_approved'));
      service.dispatch('settings.update', {
        'values': {
          'ai_report_helpers': [id],
        },
      });
      expect(
        (service.dispatch('reports.helpers', {})['helpers'] as List)
            .singleWhere((h) => h['command'] == 'local-helper')['approved'],
        true,
      );
      // Past both gates: the next check is the log itself.
      expect(generate, fails('log_off'));
    });
  });
}
