import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/src/agent_benchmark.dart';
import 'package:maprisma_core/src/benchmark_sandbox.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  const agent = 'pi';
  late Directory root;
  late String socket;
  late HttpServer server;
  setUp(() async {
    root = Directory.systemTemp.createTempSync('bench-');
    socket = '${root.path}/bridge';
    final address = InternetAddress(socket, type: InternetAddressType.unix);
    server = await HttpServer.bind(address, 0);
  });
  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });
  test(
    'a failed private OpenClaw gateway exits before the prompt timeout',
    () async {
      final path = Link('${root.path}/openclaw')..createSync('/usr/bin/false');
      final child = await launchBenchmarkAgent(
        agent: 'openclaw',
        program: path.path,
        home: root.path,
        socket: socket,
        model: 'local',
        context: 65536,
        prompt: '',
        marker: '',
        session: true,
      );
      addTearDown(() {
        child.kill(ProcessSignal.sigkill);
      });
      child.stdout.drain<void>().ignore();
      child.stderr.drain<void>().ignore();
      expect(
        await child.exitCode.timeout(const Duration(seconds: 8)),
        isNot(0),
      );
      await child.stdin.close();
    },
  );
  test(
    'unsupported agents and ordinary files as sockets are refused',
    () async {
      for (final (name, path) in [('other', socket), (agent, '/dev/null')]) {
        await expectLater(
          launchBenchmarkAgent(
            agent: name,
            program: '/bin/$name',
            home: root.path,
            socket: path,
            model: 'test',
            context: 65536,
            prompt: 'Read proof.txt',
            marker: 'proof',
          ),
          throwsFormatException,
        );
      }
    },
  );
  test('single-turn agents refuse session launches', () async {
    for (final name in ['opencode', 'dsh']) {
      final bin = Link('${root.path}/$name')..createSync('/usr/bin/false');
      await expectLater(
        launchBenchmarkAgent(
          agent: name,
          program: bin.path,
          home: root.path,
          socket: socket,
          model: 'test',
          context: 65536,
          prompt: '',
          marker: '',
          session: true,
        ),
        throwsFormatException,
      );
    }
  });
  test(
    'only the synthetic file, model and relay reach the agent',
    () async {
      final binary = File('${root.path}/pi');
      final secret = File('${root.path}/private')..writeAsStringSync('private');
      binary.writeAsStringSync(
        r'''#!/bin/bash
set -eu
test "$HOME" = /home/bench
test "$PWD" = /project
test -z "${SSH_AUTH_SOCK-}${HTTP_PROXY-}${API_KEY-}"
test ! -e SECRET_PLACEHOLDER
test ! -w /project/proof.txt
test "$(wc -c </project/proof.txt)" -eq 8
test "$(cat /project/proof.txt)" = '1234abcd'
test ! -e /tmp/injected
test "$(readlink /proc/self/ns/net)" != NET_NAMESPACE
test -f "$HOME/.pi/agent/models.json"
exec 3<>/dev/tcp/127.0.0.1/8080
printf 'GET /v1/models HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' >&3
cat <&3
'''
            .replaceFirst('SECRET_PLACEHOLDER', '"${secret.path}"')
            .replaceFirst(
              'NET_NAMESPACE',
              '"${Link('/proc/self/ns/net').targetSync()}"',
            ),
      );
      await Process.run('/usr/bin/chmod', ['700', binary.path]);
      final link = Link('${root.path}/bin/pi');
      link.parent.createSync();
      link.createSync(binary.path);
      server.listen((req) {
        expect(req.uri.path, '/v1/models');
        req.response.write('received');
        req.response.close();
      });
      final result = await _run(
        await launchBenchmarkAgent(
          agent: agent,
          program: link.path,
          home: root.path,
          socket: socket,
          model: r'$(touch /tmp/injected)',
          context: 65536,
          prompt: r'$(touch /tmp/injected)',
          marker: '1234abcd',
        ),
      );
      expect(result, contains('received'));
      expect(secret.readAsStringSync(), 'private');
      expect(Directory('${root.path}/.pi').existsSync(), isFalse);
    },
    skip:
        !File('/usr/bin/bwrap').existsSync() ||
        !File('/usr/bin/socat').existsSync(),
  );
  // Opt in with an absolute BENCH_<AGENT> (and BENCH_DSH_HOME for a staged DSH)
  // executable. Only the local responder below handles requests.
  for (final name in ['pi', 'omp', 'hermes', 'openclaw', 'opencode', 'dsh']) {
    final path = Platform.environment['BENCH_${name.toUpperCase()}'];
    if (path == null) continue;
    for (final read in [false, true]) {
      test(
        'installed $name with a synthetic provider (${read ? "tool" : "arithmetic"})',
        () async {
          const expected = 'Qwen3.5-0.8B-Q8_0';
          final proof = read ? '372651' : '12';
          final upstream = await HttpServer.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          final run = BenchmarkRun(
            upstream.port,
            Posix().uid,
            expected,
            marker: read ? proof : '',
          );
          addTearDown(() async {
            run.close();
            await upstream.close(force: true);
          });
          server.listen(run.handle);
          var requests = 0;
          var answered = false;
          upstream.listen((req) async {
            final response = req.response;
            final raw = await utf8.decoder.bind(req).join();
            final data = jsonDecode(raw) as Map;
            expect(data['model'], expected);
            expect(req.uri.path, '/v1/chat/completions');
            requests++;
            if (read && requests == 1) expect(raw, isNot(contains(proof)));
            final second =
                !read ||
                (data['messages'] as List).any(
                  (m) =>
                      m['role'] == 'tool' &&
                      m['content'].toString().contains(proof),
                );
            if (second) answered = true;
            final tool = name == 'hermes' ? 'read_file' : 'read';
            final params = {
              (name == 'dsh' ? 'file_path' : 'path'): '/project/proof.txt',
            };
            if (second) {
              expect(data.containsKey('tools'), isFalse);
            } else {
              expect(
                (data['tools'] as List).map((t) => t['function']['name']),
                [tool],
              );
            }
            final call = {
              'id': 'call_1',
              'type': 'function',
              'function': {'name': tool, 'arguments': jsonEncode(params)},
            };
            final stream = data['stream'] == true;
            final msg = {
              'role': 'assistant',
              if (second)
                'content': proof
              else
                'tool_calls': [
                  {if (stream) 'index': 0, ...call},
                ],
            };
            final chunk = {
              'id': 'chatcmpl-test',
              'model': expected,
              'created': 1720000000,
              'object': stream ? 'chat.completion.chunk' : 'chat.completion',
              'choices': [
                {
                  'index': 0,
                  (stream ? 'delta' : 'message'): msg,
                  'finish_reason': second ? 'stop' : 'tool_calls',
                },
              ],
              'usage': {
                'prompt_tokens': 5,
                'completion_tokens': 2,
                'total_tokens': 7,
              },
            };
            response.headers.contentType = stream
                ? ContentType('text', 'event-stream')
                : ContentType.json;
            response.write(
              stream
                  ? 'data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n'
                  : jsonEncode(chunk),
            );
            await response.close();
          });
          final text = await _run(
            await launchBenchmarkAgent(
              agent: name,
              program: path,
              home:
                  (name == 'dsh'
                      ? Platform.environment['BENCH_DSH_HOME']
                      : null) ??
                  Platform.environment['HOME']!,
              socket: socket,
              model: expected,
              context: 65536,
              prompt: read
                  ? 'Read /project/proof.txt once using your file reading tool. Reply with the six digits inside the file only. Omit line numbers.'
                  : 'What is 7 plus 5? Reply only with the number.',
              marker: read ? proof : '',
            ),
          );
          expect(
            answered,
            isTrue,
            reason: text.substring(0, text.length.clamp(0, 200)),
          );
          final result = run.score(agentAnswer(name, text));
          expect(result['correct'], isTrue);
          if (read) expect(result['tool'], isTrue);
          expect(requests, greaterThanOrEqualTo(read ? 2 : 1));
        },
      );
    }
  }
}

Future<String> _run(Process child) async {
  await child.stdin.close();
  final stdout = child.stdout.transform(utf8.decoder).join();
  final stderr = child.stderr.transform(utf8.decoder).join();
  final exit = await child.exitCode.timeout(
    const Duration(seconds: 15),
    onTimeout: () {
      child.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
  expect(exit, 0, reason: await stderr);
  return stdout;
}
