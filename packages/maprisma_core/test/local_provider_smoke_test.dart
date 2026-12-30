@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/model_guard.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_config.dart';
import 'package:maprisma_core/src/provider_config_files.dart';
import 'package:maprisma_core/src/provider_ops.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';

void main() {
  test(
    'the smoke probe requires a loaded model and checks runtime metrics',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final rt = RuntimeRecord('ollama', 'Fixture')
        ..installed = true
        ..running = true
        ..address = '127.0.0.1:${server.port}';
      var posts = 0;
      server.listen((request) async {
        final Map reply;
        if (request.uri.path == '/models') {
          reply = {
            'data': [
              for (final state in ['sleeping', 'loading'])
                {
                  'id': state,
                  'status': {'value': state},
                },
            ],
          };
        } else if (request.uri.path == '/api/ps') {
          reply = {
            'models': [
              {'name': 'fixture', 'context_length': 8192},
            ],
          };
        } else {
          expect(request.uri.path, '/api/generate');
          expect(request.method, 'POST');
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          expect(body['model'], 'fixture');
          expect(body['options']['num_predict'], 8);
          posts++;
          reply = {
            'response': 'OK',
            'done': true,
            'prompt_eval_count': 4,
            'prompt_eval_duration': 100000000,
            'eval_count': 2,
            'eval_duration': 500000000,
          };
        }
        request.response.write(jsonEncode(reply));
        await request.response.close();
      });
      final files = ScanFiles(AppIdentity());
      final router = RuntimeRecord('llamacpp', 'Fixture')
        ..installed = true
        ..running = true
        ..address = rt.address;
      expect(await _probe(files, router, ['sleeping', 'loading']), isNull);
      expect(await _probe(files, rt, ['unloaded']), isNull);
      expect(posts, 0);
      expect(
        await _probe(files, rt, ['fixture']),
        'window 8192, prompt 40.0 tok/s, generation 4.0 tok/s',
      );
      expect(posts, 1);
    },
  );

  test(
    'already loaded local models answer a short synthetic request',
    () async {
      final identity = AppIdentity();
      final files = ScanFiles(identity);
      final store = ProviderConfigFiles(
        files,
        ConfigFiles(Posix(), identity.home),
      );
      var tested = 0;
      for (final rt in ProviderScans(files).scan()) {
        if (!rt.installed || !configurable(rt.key)) continue;
        if (!rt.running) {
          stdout.writeln('${rt.key} — stopped');
          continue;
        }
        final facts = await store.collect(rt);
        // A remote Ollama alias may have a manifest without local weights.
        final models = (facts['models'] as List)
            .cast<Map>()
            .where((m) => rt.key != 'ollama' || configInt(m['size']) > 0)
            .map((m) => m['name'] as String);
        final result = await _probe(files, rt, models);
        if (result != null) tested++;
        stdout.writeln(
          '${rt.key} — ${result ?? "skipped, no confirmed loaded local model"}',
        );
      }
      if (tested == 0) markTestSkipped('No eligible running endpoint');
    },
    skip: Platform.environment['MAPRISMA_LIVE_INFERENCE_TESTS'] != '1'
        ? 'Opt in to short local inference requests'
        : false,
    timeout: const Timeout(Duration(minutes: 7)),
  );
}

// The inventory's loaded flag also includes sleeping or loading models.
// Recheck the state on the same account-owned port immediately before use.
Future<String?> _probe(
  ScanFiles files,
  RuntimeRecord rt,
  Iterable<String> installed,
) async {
  final endpoint = parseEndpoint(rt.address);
  final port = portOf(rt), uid = files.posix.uid;
  if (!rt.running ||
      !rt.installed ||
      endpoint == null ||
      endpoint.scheme != 'http' ||
      !const {'127.0.0.1', 'localhost', '0.0.0.0'}.contains(endpoint.host) ||
      port == 0 ||
      endpoint.port != port ||
      !ownPort(port, uid)) {
    return null;
  }
  final states = await GpuUsage(files, ProviderScans(files)).loadedModels(rt);
  final model = installed
      .where((m) => m.isNotEmpty && states[m.toLowerCase()] == 'loaded')
      .firstOrNull;
  if (model == null) return null;
  const prompt = 'Reply with OK.';
  final (path, body) = switch (rt.key) {
    'ollama' => (
      '/api/generate',
      {
        'model': model,
        'prompt': prompt,
        'stream': false,
        'options': {'num_predict': 8},
      },
    ),
    'llamacpp' || 'jan' => (
      '/completion',
      {'model': model, 'prompt': prompt, 'n_predict': 8, 'stream': false},
    ),
    'koboldcpp' => ('/api/v1/generate', {'prompt': prompt, 'max_length': 8}),
    _ => (
      '/v1/chat/completions',
      {
        'model': model,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
        'max_tokens': 8,
        'stream': false,
      },
    ),
  };
  final reply = await httpJson(
    port,
    path,
    uid,
    method: 'POST',
    body: body,
    timeout: const Duration(seconds: 45),
  );
  if (reply is! Map || reply['error'] != null) fail('${rt.key} request failed');
  final text = switch (reply) {
    {'response': String r, 'done': true} => r,
    {'content': String r} => r,
    {'choices': [{'message': {'content': String r}}, ...]} => r,
    {'results': [{'text': String r}, ...]} => r,
    _ => '',
  };
  if (text.trim().isEmpty) fail('${rt.key} returned no text');
  final timings = reply['timings'] as Map? ?? const {};
  final settings = reply['generation_settings'] as Map? ?? const {};
  dynamic window =
      reply['n_ctx'] ?? reply['context_length'] ?? settings['n_ctx'];
  if (window == null && (rt.key == 'llamacpp' || rt.key == 'jan')) {
    final props = await httpJson(
      port,
      '/props?model=${Uri.encodeQueryComponent(model)}',
      uid,
    );
    if (props case {'default_generation_settings': {'n_ctx': final context}}) {
      window = context;
    }
  }
  if (rt.key == 'ollama' || rt.key == 'lmstudio') {
    final ollama = rt.key == 'ollama';
    final status = await httpJson(
      port,
      ollama ? '/api/ps' : '/api/v0/models',
      uid,
    );
    final rows = status is Map ? status[ollama ? 'models' : 'data'] : null;
    if (rows is List) {
      final row = rows
          .whereType<Map>()
          .where((r) => r[ollama ? 'name' : 'id'] == model)
          .firstOrNull;
      window ??= row?[ollama ? 'context_length' : 'loaded_context_length'];
    }
  }
  if (window != null && (window is! int || window <= 0)) {
    fail('${rt.key} invalid runtime window');
  }
  String rate(String name, String prefix) {
    dynamic value = timings[name];
    final count = reply['${prefix}_count'], ns = reply['${prefix}_duration'];
    if (count is num && ns is num && ns > 0) value = count * 1e9 / ns;
    if (value == null) return 'unreported';
    if (value is! num || !value.isFinite || value < 0) {
      fail('${rt.key} invalid throughput');
    }
    return '${value.toStringAsFixed(1)} tok/s';
  }

  return 'window ${window ?? "unreported"}, prompt ${rate("prompt_per_second", "prompt_eval")}, generation ${rate("predicted_per_second", "eval")}';
}
