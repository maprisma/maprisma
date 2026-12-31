import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/src/draft_workload.dart';
import 'package:maprisma_core/src/llama_probe.dart';
import 'package:test/test.dart';

final class _Server {
  final inputs = <List<int>>[];
  final texts = <String>[];
  final progress = <double>[];
  int ms = 0;
  bool active = false, overlap = false;
  int? failAt;
  Map update = {};

  Future<Map?> request(String path, [Map? body]) async {
    if (active) overlap = true;
    active = true;
    await Future<void>.delayed(Duration.zero);
    active = false;
    if (path == '/tokenize') {
      final text = body!['content'] as String;
      texts.add(text);
      return {'tokens': utf8.encode(text)};
    }
    if (path != '/completion' ||
        body!['cache_prompt'] != false ||
        body['stream'] != false ||
        body['ignore_eos'] != true ||
        body['temperature'] != 0) {
      throw StateError('Unexpected request');
    }
    final n = inputs.length;
    final tokens = body['prompt'] as List<int>;
    final count = body['n_predict'];
    inputs.add(tokens);
    ms += [12000, 450, 98, 321][n];
    return {
      'content': 'Use a clean measuring cup at each station.',
      'tokens_evaluated': tokens.length,
      'tokens_predicted': count,
      'truncated': false,
      'timings': {
        'predicted_n': count,
        'predicted_per_second': [999.0, 15.5, 22.0, 8.0][n],
      },
      if (n == failAt) ...update,
    };
  }

  Future<Map> run(int context) =>
      runDraftWorkload(request, context, 1099, progress.add, clockMs: () => ms);
}

void main() {
  const refused = {'refused': 'probe'};
  test(
    'exact varied input, then three sequential uncached warm requests',
    () async {
      final server = _Server();
      final result = await server.run(8192);
      expect(result, {
        'context': 8192,
        'tested_tokens': 7936,
        'startup_ms': 1099,
        'rounds': 3,
        'warm_ms': 321,
        'tokens_per_second': 15.5,
        'complete': true,
      });
      expect(server.overlap, isFalse);
      expect(server.inputs, hasLength(4));
      expect(server.inputs.first, hasLength(7936));
      expect(server.inputs.first.toSet().length, greaterThan(32));
      expect(
        utf8.decode(server.inputs.first, allowMalformed: true),
        endsWith('Summary:'),
      );
      for (final input in server.inputs.skip(1)) {
        expect(input, server.inputs[1]);
        expect(input.length, lessThan(512));
      }
      expect(server.progress, orderedEquals(server.progress.toList()..sort()));
      expect(server.progress.last, 1);
    },
  );

  test('cap boundary and large drafts report actual coverage', () async {
    for (final size in [33024, 33025, 131072]) {
      final server = _Server();
      final result = await server.run(size);
      expect(result['context'], size);
      expect(result['tested_tokens'], 32768);
      expect(result['complete'], size == 33024);
      expect(server.inputs.first, hasLength(32768));
      expect(server.texts.toSet(), hasLength(server.texts.length));
    }
  });

  test(
    'invalid input, short output, bad timings or truncation stop the run',
    () async {
      for (final n in [0, 2]) {
        for (final update in [
          {'truncated': true},
          {'truncated': null},
          {'tokens_evaluated': 1},
          {'tokens_evaluated': 8193},
          {'tokens_predicted': 0},
          {'content': ' \n'},
          {'content': '...'},
          {'content': 'xxxxxxxx'},
          {'content': null},
          {
            'timings': {'predicted_n': 1, 'predicted_per_second': 11},
          },
          for (final speed in [0, -1, double.infinity, double.nan, 'high'])
            {
              'timings': {
                'predicted_n': n == 0 ? 24 : 64,
                'predicted_per_second': speed,
              },
            },
        ]) {
          final server = _Server()
            ..failAt = n
            ..update = update;
          expect(await server.run(4096), refused);
          expect(server.inputs, hasLength(n + 1));
        }
      }
    },
  );

  test(
    'tokenization is bounded and request errors are never returned',
    () async {
      for (final invalid in [
        null,
        [],
        ['a'],
        [-1],
        [1],
        List.filled(65537, 1),
      ]) {
        var calls = 0;
        final result = await runDraftWorkload(
          (route, [body]) async {
            calls++;
            return {'tokens': invalid};
          },
          65536,
          1,
          (_) {},
        );
        expect(result, refused);
        expect(calls, inInclusiveRange(1, 17));
      }
      expect(
        await runDraftWorkload(
          (route, [body]) async => throw TimeoutException('discard'),
          4096,
          1,
          (_) {},
        ),
        refused,
      );
      expect(
        await runDraftWorkload(
          (route, [body]) async => throw StateError('discard'),
          256,
          1,
          (_) {},
        ),
        refused,
      );
    },
  );

  test('private socket, fixed flags, single server and cleanup', () async {
    final root = await Directory.systemTemp.createTemp('draft-fixture-');
    addTearDown(() => root.delete(recursive: true));
    final marker = File('${root.path}/socket');
    final stub = File('${root.path}/fake.dart')..writeAsStringSync(_fakeServer);
    final result = await probeDraft(
      Platform.resolvedExecutable,
      {'LLAMA_ARG_HOST': '0.0.0.0'},
      ['--disable-dart-dev', stub.path, marker.path],
      4096,
      (_) {},
    );
    expect(result['complete'], isTrue);
    expect(result['tokens_per_second'], 3);
    expect(result['startup_ms'], greaterThan(0));
    expect(Directory(marker.readAsStringSync()).parent.existsSync(), isFalse);
  }, skip: !Platform.isLinux);

  test('draft refuses unexpected slot count or context', () async {
    final root = await Directory.systemTemp.createTemp('draft-mismatch-');
    addTearDown(() => root.delete(recursive: true));
    final stub = File('${root.path}/fake.dart')..writeAsStringSync(_fakeServer);
    for (final kind in ['slots', 'window']) {
      final marker = File('${root.path}/$kind');
      expect(
        await probeDraft(
          Platform.resolvedExecutable,
          {},
          ['--disable-dart-dev', stub.path, marker.path],
          4096,
          (_) {},
        ),
        refused,
      );
      expect(Directory(marker.readAsStringSync()).parent.existsSync(), isFalse);
    }
  }, skip: !Platform.isLinux);

  test(
    'existing tuning probe still reports prompt and generation rates',
    () async {
      final root = await Directory.systemTemp.createTemp('draft-legacy-');
      addTearDown(() => root.delete(recursive: true));
      final stub = File('${root.path}/fake.dart')
        ..writeAsStringSync(_fakeServer);
      final rate = await probeLlamaServer(Platform.resolvedExecutable, {}, [
        '--disable-dart-dev',
        stub.path,
        '${root.path}/socket',
      ], 4096);
      expect(rate, (pp: 352, tg: 2));
    },
    skip: !Platform.isLinux,
  );

  test(
    'cancellation stops a pending completion and removes the private server',
    () async {
      final root = await Directory.systemTemp.createTemp('draft-stop-');
      addTearDown(() => root.delete(recursive: true));
      final marker = File('${root.path}/socket.pause');
      final started = File('${marker.path}.pid');
      final stub = File('${root.path}/fake.dart')
        ..writeAsStringSync(_fakeServer);
      final launcher = File('${root.path}/worker.dart')
        ..writeAsStringSync(r"""
import 'dart:io';
import 'package:maprisma_core/src/llama_probe.dart';
Future<void> main(List<String> args) async {
  await probeDraft(Platform.resolvedExecutable, {},args,4096,(_){});
}
""");
      final worker = await Process.start(
        Platform.resolvedExecutable,
        [
          '--packages=${File('.dart_tool/package_config.json').absolute.path}',
          launcher.path,
          '--disable-dart-dev',
          stub.path,
          marker.path,
        ],
        environment: {'TMPDIR': root.path},
      );
      addTearDown(() => worker.kill(ProcessSignal.sigkill));
      for (
        var i = 0;
        i < 200 && (!started.existsSync() || started.lengthSync() == 0);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final serverPid = int.parse(started.readAsStringSync());
      expect(worker.kill(), isTrue);
      expect(await worker.exitCode.timeout(const Duration(seconds: 5)), 143);
      expect(Directory('/proc/$serverPid').existsSync(), isFalse);
      expect(Directory(marker.readAsStringSync()).parent.existsSync(), isFalse);
    },
    skip: !Platform.isLinux,
  );
}

const _fakeServer = r"""
import 'dart:io';
import 'dart:convert';
Future<void> main(List<String> args) async {
  final socket=args.last;
  if (args.skip(1).take(8).join(' ')!='--ctx-size 4096 --parallel 1 --fit off --no-webui --host' ||
      Platform.environment.containsKey('LLAMA_ARG_HOST') ||
      Directory(socket).parent.statSync().mode & 63 != 0) exit(3);
  File(args.first).writeAsStringSync(socket);
  final server=await HttpServer.bind(InternetAddress(socket,type:InternetAddressType.unix),0);
  var completions=0;
  await for(final request in server){
    final body=request.method=='GET'?{}:jsonDecode(await utf8.decoder.bind(request).join());
    if (request.uri.path == '/completion' && args.first.endsWith('.pause')) {
      File('${args.first}.pid').writeAsStringSync('$pid');
      await Future<void>.delayed(const Duration(seconds: 30));
    }
    final data=switch(request.uri.path){
      '/health'=>{'status':'ok'},
      '/props'=>{
        'default_generation_settings':{'n_ctx':args.first.endsWith('/window')?2048:4096},
        'total_slots':args.first.endsWith('/slots')?2:1,
      },
      '/tokenize'=>{'tokens':utf8.encode(body['content'])},
      '/completion'=>{
        'content':'A measured result','truncated':false,
        'tokens_evaluated':body['prompt'].length,'tokens_predicted':body['n_predict'],
        'timings':{
          'predicted_n':body['n_predict'],
          'prompt_per_second':351.8,
          'predicted_per_second':++completions,
        },
      },
      _=>throw StateError('Unexpected endpoint'),
    };
    request.response.write(jsonEncode(data));
    await request.response.close();
  }
}
""";
