import 'dart:io';
import 'package:maprisma_core/src/provider_measure.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:test/test.dart';

void main() {
  test(
    'only an installed inventory model is eligible and paths cannot be supplied',
    () {
      final rt = RuntimeRecord('strata', 'Strata')
        ..installed = true
        ..models = ['coder'];
      final args = {'key': 'strata', 'model': 'coder', 'profile': 'balanced'};
      expect(validMeasureRequest(args, rt), Platform.isLinux);
      expect(validMeasureRequest({...args, 'model': '../other'}, rt), isFalse);
      expect(validMeasureRequest({...args, 'url': 'remote'}, rt), isFalse);
      expect(validMeasureRequest({...args, 'profile': 'invalid'}, rt), isFalse);
      rt.installed = false;
      expect(validMeasureRequest(args, rt), isFalse);
    },
  );
  test(
    'Ollama never takes over a busy server or invokes a remote model',
    () async {
      final paths = <String>[];
      for (final busy in [true, false]) {
        final result = await measureOllama(
          (path, body) async {
            paths.add(path);
            if (path == '/api/ps') {
              return {
                'models': [
                  if (busy) {'name': 'other'},
                ],
              };
            }
            return {'remote_host': 'example', 'model_info': {}};
          },
          'local',
          'balanced',
          32768,
          200,
        );
        expect(result, contains('refused'));
      }
      expect(paths, ['/api/ps', '/api/ps', '/api/show']);
    },
  );
  test(
    'Ollama checks actual context and VRAM and trades speed against capacity',
    () async {
      var requested = 0;
      var clamp = false;
      Future<dynamic> api(String path, Map? body) async {
        if (path == '/api/ps') {
          return {
            'models': [
              if (requested != 0)
                {
                  'model': 'local',
                  'context_length': clamp ? 4096 : requested,
                  'size': 100,
                  'size_vram': 100,
                },
            ],
          };
        }
        if (path == '/api/show') return {'model_info': {}};
        expect(path, '/api/generate');
        requested = body!['options']['num_ctx'] as int;
        return {
          'model': 'local',
          'response': 'A story',
          'done': true,
          'eval_count': 128,
          'eval_duration': requested == 4096 ? 1000000000 : 1090000000,
        };
      }

      for (final goal in ['balanced', 'fast', 'long_context']) {
        requested = 0;
        final result = await measureOllama(api, 'local', goal, 32768, 200);
        expect(result['recommended'], goal == 'fast' ? 4096 : 32768);
        expect(result['samples'], hasLength(2));
      }
      requested = 0;
      clamp = true;
      expect(
        (await measureOllama(
          api,
          'local',
          'balanced',
          32768,
          200,
        ))['recommended'],
        4096,
      );
      requested = 0;
      expect(
        await measureOllama(api, 'local', 'balanced', 32768, 50),
        contains('refused'),
      );
    },
  );
  test('local chat comparisons require real output and usage', () async {
    expect(
      await measureChat((_, _) async => {'choices': []}, 'local'),
      contains('refused'),
    );
    final inputs = <int>[];
    final result = await measureChat((path, body) async {
      expect(path, '/v1/chat/completions');
      expect(body!['model'], 'local');
      inputs.add((body['messages'][0]['content'] as String).length);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      return {
        'choices': [
          {
            'message': {'content': 'ok'},
          },
        ],
        'usage': {'completion_tokens': 2, 'prompt_tokens': inputs.last},
      };
    }, 'local');
    expect(inputs.last, greaterThan(inputs.first));
    expect(result['samples'], hasLength(2));
  });
  test(
    'Strata reports only confirmed measurements and omits the raw profile',
    () {
      final raw = {
        'ok': true,
        'result': <String, dynamic>{
          'outcome': 'improved',
          'base': {'decode_tok_s': 90},
          'chosen': {'decode_tok_s': 101},
          'settings': {'local': 'private'},
        },
      };
      final result = strataResult(raw, 'coder');
      expect(result['samples'].last['tg'], 101);
      expect(result.toString(), isNot(contains('private')));
      (raw['result'] as Map)['outcome'] = 'inconclusive';
      expect(strataResult(raw, 'coder'), contains('refused'));
    },
  );
}
