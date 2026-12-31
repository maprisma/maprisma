import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'desktop.dart';
import 'ollama_workload.dart';
import 'scan_files.dart';

final _part = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]*$');
bool ollamaProbeName(String name) {
  final fields = name.split(':');
  if (fields.length != 2 || fields.first.split('/').length > 2) return false;
  return [
    ...fields.first.split('/'),
    fields.last,
  ].every((part) => _part.hasMatch(part) && !part.contains('..'));
}

Never _unsupported() => throw const FormatException('unsupported');

/// Expose only this manifest and its declared local layers. The store itself
/// stays outside the mount namespace, including its metadata and other tags.
final class OllamaProbe {
  OllamaProbe._(this.digest, this.mounts, this.identity);
  final String digest;
  final List<String> mounts;
  final List<Object> identity;

  factory OllamaProbe(ScanFiles files, String folder, String model) {
    if (!ollamaProbeName(model) || !p.isAbsolute(folder)) _unsupported();
    final root = Directory(folder).resolveSymbolicLinksSync();
    final name = model.split(':');
    final parts = name.first.split('/');
    if (parts.length == 1) parts.insert(0, 'library');
    final tail = p.joinAll([...parts, name.last]);
    final legacy = 'manifests/registry.ollama.ai/$tail';
    final modern = 'manifests-v2/ollama.com/$tail';
    final old = File('$root/$legacy').existsSync();
    if (old && File('$root/$modern').existsSync()) _unsupported();
    final manifest = old ? legacy : modern;
    final path = '$root/$manifest';
    final resolved = File(path).resolveSymbolicLinksSync();
    final blobRoot = '$root/blobs';
    if (files.credential(resolved) ||
        resolved != path &&
            (p.dirname(resolved) != blobRoot ||
                !RegExp(
                  r'^sha256-[a-f0-9]{64}$',
                ).hasMatch(p.basename(resolved)))) {
      _unsupported();
    }
    final bytes = files.bytes(resolved, limit: 1000000);
    if (bytes == null) _unsupported();
    final digest = sha256.convert(bytes).toString();
    final doc = jsonDecode(utf8.decode(bytes));
    if (doc is! Map ||
        doc['schemaVersion'] != 2 ||
        doc['config'] is! Map ||
        doc['layers'] is! List ||
        (doc['layers'] as List).length > 64) {
      _unsupported();
    }
    final mounts = <String>[];
    final identity = <Object>[model, root, digest];
    void remember(String file) {
      final sig = files.posix.signature(file);
      if (sig == null) _unsupported();
      identity.add([file, sig]);
    }

    remember(resolved);
    if (old) {
      mounts.addAll(['--ro-bind', resolved, '/models/$manifest']);
    } else {
      if (resolved != '$blobRoot/sha256-$digest') _unsupported();
      mounts.addAll([
        '--ro-bind',
        resolved,
        '/models/blobs/sha256-$digest',
        '--symlink',
        '../../../../blobs/sha256-$digest',
        '/models/$manifest',
      ]);
    }
    var weights = 0;
    final seen = <String>{digest};
    for (final layer in [doc['config'], ...doc['layers'] as List]) {
      if (layer is! Map || layer['size'] is! int) _unsupported();
      final hash = RegExp(
        r'^sha256:([a-f0-9]{64})$',
      ).firstMatch(layer['digest'].toString())?[1];
      if (hash == null) _unsupported();
      if (layer['mediaType'] == 'application/vnd.ollama.image.model') weights++;
      if (!seen.add(hash)) continue;
      final file = '$blobRoot/sha256-$hash';
      final info = File(file).statSync();
      if (info.type != FileSystemEntityType.file ||
          info.size != layer['size'] ||
          File(file).resolveSymbolicLinksSync() != file) {
        _unsupported();
      }
      remember(file);
      mounts.addAll(['--ro-bind', file, '/models/blobs/sha256-$hash']);
    }
    if (weights != 1) _unsupported();
    final binary = whichIn(
      'ollama',
      files.identity.environment['PATH'],
      absoluteOnly: true,
    );
    if (binary == null) _unsupported();
    final real = File(binary).resolveSymbolicLinksSync();
    if (files.credential(real) ||
        p.basename(real) != 'ollama' ||
        p.basename(p.dirname(real)) != 'bin') {
      _unsupported();
    }
    remember(real);
    mounts.addAll(['--ro-bind', real, '/opt/ollama/bin/ollama']);
    final library = p.join(p.dirname(p.dirname(real)), 'lib', 'ollama');
    if (Directory(library).existsSync()) {
      if (Directory(library).resolveSymbolicLinksSync() != library) {
        _unsupported();
      }
      remember(library);
      mounts.addAll(['--ro-bind', library, '/opt/ollama/lib/ollama']);
    }
    return OllamaProbe._(digest, mounts, identity);
  }
}

const _inner = '/opt/maprisma-probe';
const _refused = {'refused': 'probe'};

/// A fresh PID namespace contains the runner children even on forced worker
/// exit. Only the inner core talks to loopback. No host port is ever tried.
Future<Map<String, dynamic>> probeOllama(
  OllamaProbe probe,
  String model,
  Map<String, String> options,
  int smaller,
  List<String> codes,
  void Function(double) progress,
) async {
  if (!File('/usr/bin/bwrap').existsSync() ||
      !Platform.resolvedExecutable.endsWith('/maprisma-core')) {
    return {'refused': 'unsupported'};
  }
  final args = [
    '--new-session',
    '--die-with-parent',
    '--unshare-user',
    '--unshare-net',
    '--unshare-pid',
    '--unshare-ipc',
    '--clearenv',
    '--proc',
    '/proc',
    '--dev',
    '/dev',
    '--ro-bind',
    '/sys',
    '/sys',
    '--ro-bind',
    '/usr',
    '/usr',
    for (final path in [
      '/lib',
      '/lib64',
      '/bin',
      '/etc/ld.so.cache',
      '/etc/passwd',
      '/etc/group',
      '/etc/hosts',
    ]) ...['--ro-bind-try', path, path],
    for (final path in [
      '/dev/dri',
      '/dev/kfd',
      '/dev/nvidiactl',
      '/dev/nvidia-uvm',
      for (var i = 0; i < 8; i++) '/dev/nvidia$i',
    ]) ...['--dev-bind-try', path, path],
    '--tmpfs',
    '/tmp',
    '--dir',
    '/home/test',
    '--dir',
    '/models/blobs',
    '--dir',
    '/models/manifests',
    '--dir',
    '/models/manifests-v2',
    ...probe.mounts,
    '--ro-bind',
    Platform.resolvedExecutable,
    _inner,
    '--chdir',
    '/home/test',
    '--setenv',
    'HOME',
    '/home/test',
    '--setenv',
    'PATH',
    '/usr/bin',
    '--setenv',
    'LANG',
    'C.UTF-8',
    '--',
    _inner,
    '--ollama-probe',
  ];
  final sandbox = await Process.start(
    '/usr/bin/bwrap',
    args,
    workingDirectory: '/',
    includeParentEnvironment: false,
  );
  sandbox.stderr.drain<void>();
  try {
    sandbox.stdin.writeln(
      jsonEncode({
        'model': model,
        'options': options,
        'smaller': smaller,
        'codes': codes,
        'digest': probe.digest,
      }),
    );
    await sandbox.stdin.close();
    Map<String, dynamic>? result;
    await sandbox.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          final data = jsonDecode(line);
          if (data is num && data >= 0 && data <= 1) {
            progress(data.toDouble());
          } else if (data is Map<String, dynamic> && result == null) {
            result = data;
          } else {
            throw const FormatException('Invalid test reply');
          }
        })
        .timeout(const Duration(minutes: 10));
    final status = await sandbox.exitCode.timeout(const Duration(seconds: 5));
    return status == 0 ? result ?? _refused : _refused;
  } on TimeoutException {
    return _refused;
  } finally {
    sandbox.kill(ProcessSignal.sigkill);
    await sandbox.exitCode;
  }
}

/// Private entry point of the bundled AOT core inside Bubblewrap.
Future<int> ollamaProbeMain() async {
  if (!Platform.isLinux || Platform.resolvedExecutable != _inner || pid != 2) {
    return 2;
  }
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 2)
    ..findProxy = (_) => 'DIRECT';
  Future<Map?> request(String route, Map? body) async {
    final req = await client.openUrl(
      body == null ? 'GET' : 'POST',
      Uri.http('127.0.0.1:11434', route),
    );
    req.followRedirects = false;
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final response = await req.close();
    final bytes = <int>[];
    await for (final chunk in response) {
      // A non-streaming generation can include the entire prompt as an
      // array of token IDs. Keep this reply bounded and discard that array.
      final limit = route == '/api/generate' ? 1024 * 1024 : 65536;
      if (bytes.length + chunk.length > limit) throw const FormatException();
      bytes.addAll(chunk);
    }
    if (response.statusCode != 200) return null;
    final result = jsonDecode(utf8.decode(bytes));
    if (result is! Map) return null;
    result.remove('context');
    return result;
  }

  Process? server;
  try {
    final data = jsonDecode(await stdin.transform(utf8.decoder).join()) as Map;
    final settings = Map<String, String>.from(data['options'] as Map);
    final timer = Stopwatch()..start();
    server = await Process.start(
      '/opt/ollama/bin/ollama',
      ['serve'],
      environment: {
        ...settings,
        'OLLAMA_HOST': '127.0.0.1:11434',
        'OLLAMA_MODELS': '/models',
        'OLLAMA_NO_CLOUD': '1',
        'OLLAMA_NOPRUNE': '1',
        'OLLAMA_VULKAN': '1',
      },
    );
    server.stdout.drain<void>();
    server.stderr.drain<void>();
    var stopped = false;
    unawaited(
      server.exitCode.then((_) {
        stopped = true;
      }),
    );
    while (true) {
      if (stopped || timer.elapsed.inSeconds >= 20) return 1;
      try {
        if ((await request('/api/version', null))?['version'] is String) break;
      } on SocketException {
        // Wait for this isolated server to bind.
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final startup = timer.elapsedMilliseconds;
    final result = await runOllamaWorkload(
      request: request,
      model: data['model'] as String,
      context: int.parse(settings['OLLAMA_CONTEXT_LENGTH']!),
      smallerContext: data['smaller'] as int,
      codes: List<String>.from(data['codes'] as List),
      digest: data['digest'] as String,
      progress: stdout.writeln,
    );
    if (result['startup_ms'] is int) {
      result['startup_ms'] = (result['startup_ms'] as int) + startup;
      result.remove('gpu_bytes');
    }
    stdout.writeln(jsonEncode(result));
    await stdout.flush();
    return 0;
  } on Object {
    return 1;
  } finally {
    client.close(force: true);
    server?.kill(ProcessSignal.sigkill);
  }
}
