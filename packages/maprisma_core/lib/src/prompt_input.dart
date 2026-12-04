import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:path/path.dart' as p;

import 'posix_ffi.dart';

/// How a prompt reaches an agent (Maprisma 2.2.4): never in its process
/// arguments, which every local account can read in `/proc/<pid>/cmdline`.
///
/// - A run without a terminal ([ask], [research], [project], [rewrite],
///   [advise]) sends the prompt on the agent's stdin: `stdin = true` (the
///   text, UTF-8) or `stdin = "agy-stream-json"` (one stream-json user event,
///   the answer as stream-json events, [agyStreamJsonAnswer]).
/// - An agent that cannot read stdin, and a [task] in a terminal tab (its
///   stdin is the terminal), gets a private file instead: `{prompt_file}` is
///   its path, `{prompt_file_instruction}` a fixed sentence naming it. Only
///   that path or sentence is ever in argv.
const promptPlaceholder = '{prompt}';
const promptFilePlaceholder = '{prompt_file}';
const promptFileInstructionPlaceholder = '{prompt_file_instruction}';
const promptFilePlaceholders = {
  promptFilePlaceholder,
  promptFileInstructionPlaceholder,
};
const agyStreamJson = 'agy-stream-json';

/// A table's `stdin` value when it says how the prompt goes on stdin.
bool validPromptStdin(Object? value) => value == true || value == agyStreamJson;

/// The bytes an agent gets on stdin for [prompt] (NULs dropped): the text,
/// or for agy one stream-json user event (JSON-encoded, newline-ended).
List<int> promptStdinBytes(String prompt, Object? mode) =>
    utf8.encode(promptStdinText(prompt, mode));

String promptStdinText(String prompt, Object? mode) {
  final clean = prompt.replaceAll('\x00', '');
  if (mode != agyStreamJson) return clean;
  return '${jsonEncode({
    'event': 'user',
    'message': {
      'role': 'user',
      'content': [
        {'type': 'text', 'text': clean},
      ],
    },
  })}\n';
}

/// agy's answer in its stream-json output: the `response` of the `result`
/// event when its status is SUCCESS; a FormatException with its error
/// otherwise; null while no result event has come. Other events (init,
/// step_update) and lines that are not JSON are ignored.
String? agyStreamJsonAnswer(String output) {
  String? answer;
  for (final line in const LineSplitter().convert(output)) {
    final text = line.trim();
    if (!text.startsWith('{')) continue;
    Object? event;
    try {
      event = jsonDecode(text);
    } on FormatException {
      continue;
    }
    if (event is! Map || event['event'] != 'result') continue;
    final result = event['result'];
    if (result is! Map) throw const FormatException('agy: no result');
    if (result['status'] != 'SUCCESS') {
      final error = result['error'];
      final message = error is Map ? error['message'] : error;
      throw FormatException(
        'agy: ${message is String && message.isNotEmpty ? message : result['status'] ?? 'failed'}',
      );
    }
    final response = result['response'];
    answer = response is String ? response : '';
  }
  return answer;
}

/// agy's stream-json output as the text a person reads: each result event's
/// response (or its error) and every line that is not JSON (its diagnostics,
/// such as a project's denied marker), nothing of the other events. Each
/// piece ends with a newline.
final class AgyStreamJsonText extends StreamTransformerBase<String, String> {
  const AgyStreamJsonText();

  @override
  Stream<String> bind(Stream<String> stream) async* {
    var pending = '';
    Iterable<String> lines(String text) sync* {
      for (final line in const LineSplitter().convert(text)) {
        if (!line.trim().startsWith('{')) {
          if (line.trim().isNotEmpty) yield '$line\n';
          continue;
        }
        try {
          final answer = agyStreamJsonAnswer(line);
          if (answer != null && answer.isNotEmpty) yield '$answer\n';
        } on FormatException catch (error) {
          yield '${error.message}\n';
        }
      }
    }

    await for (final chunk in stream) {
      final combined = pending + chunk;
      final end = combined.lastIndexOf('\n');
      if (end < 0) {
        pending = combined;
        continue;
      }
      pending = combined.substring(end + 1);
      yield* Stream.fromIterable(lines(combined.substring(0, end)));
    }
    if (pending.isNotEmpty) yield* Stream.fromIterable(lines(pending));
  }
}

/// The fixed sentence a `{prompt_file_instruction}` becomes: no word of the
/// prompt, only where it is.
String promptFileInstruction(String path) =>
    'Your task is in $path. Read that file and follow it.';

/// [argv] with `{prompt_file}` and `{prompt_file_instruction}` filled in for
/// the file at [path].
List<String> fillPromptFile(List<String> argv, String path) => [
  for (final a in argv)
    a == promptFilePlaceholder
        ? path
        : a == promptFileInstructionPlaceholder
        ? promptFileInstruction(path)
        : a,
];

/// A look-up's argv (its adapter's [research], the agent's [binary] first):
/// only `{schema}` is filled in; the prompt goes on stdin. An argv that would
/// carry the prompt is refused (the loader drops such a table already).
List<String> researchArgv(
  List<String> research,
  String binary,
  String schemaFile,
) {
  if (research.any((a) => a.contains(promptPlaceholder))) {
    throw const FormatException('The look-up would show its prompt');
  }
  return [
    binary,
    for (final a in research.skip(1)) a == '{schema}' ? schemaFile : a,
  ];
}

/// Where private prompt files wait: `$XDG_RUNTIME_DIR/maprisma/prompts`
/// (tmpfs, this account's only, gone at logout), else [fallback] (the app's
/// private state folder).
String promptFilesDir(Map<String, String> env, String fallback) {
  final runtime = env['XDG_RUNTIME_DIR'] ?? '';
  if (runtime.isNotEmpty &&
      p.isAbsolute(runtime) &&
      FileSystemEntity.isDirectorySync(runtime)) {
    return p.join(runtime, 'maprisma', 'prompts');
  }
  return fallback;
}

/// The prompt in a fresh file (0600, random name, never through a link) in
/// [dir] (created 0700, or made 0700); its path. The caller deletes it with
/// [deletePromptFile] when the run has ended.
String writePromptFile(String prompt, String dir, {Posix? posix}) {
  final io = posix ?? Posix();
  final fd = io.privateDirectory(dir);
  try {
    io.chmod(fd, 0x1c0);
    final random = Random.secure();
    final name =
        '${[for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join()}.md';
    // O_WRONLY | O_CREAT | O_EXCL, never through a link.
    final file = io.openAt(fd, name, 1 | 0x40 | 0x80 | Posix.noFollow, 0x180);
    try {
      io.chmod(file, 0x180);
      io.write(file, utf8.encode(prompt.replaceAll('\x00', '')));
    } catch (_) {
      io.close(file);
      io.unlinkAt(fd, name);
      rethrow;
    }
    io.close(file);
    return p.join(dir, name);
  } finally {
    io.close(fd);
  }
}

/// Removes a prompt file of [writePromptFile] (gone already: fine).
void deletePromptFile(String? path) {
  if (path == null) return;
  try {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.file) File(path).deleteSync();
  } on FileSystemException {
    // gone already
  }
}

/// Prompt files older than [age] in [dir] (a run that never ended, a task
/// tab's file): removed at the next write, so none waits for long.
void prunePromptFiles(String dir, {Duration age = const Duration(hours: 24)}) {
  final now = DateTime.now();
  try {
    for (final entry in Directory(dir).listSync(followLinks: false)) {
      if (entry is! File || !entry.path.endsWith('.md')) continue;
      try {
        if (now.difference(entry.statSync().modified) > age) {
          entry.deleteSync();
        }
      } on FileSystemException {
        // gone already
      }
    }
  } on FileSystemException {
    // no folder yet
  }
}
