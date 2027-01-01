import 'dart:io';
import 'package:maprisma_core/src/desktop_clients.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  late String home, apps;
  late DesktopClients service;
  final calls = <List<String>>[];
  final denied = <String>{};
  setUp(() {
    home = Directory.systemTemp.createTempSync('clients-').path;
    apps = '$home/data/applications';
    Directory(apps).createSync(recursive: true);
    calls.clear();
    denied.clear();
    service = DesktopClients(
      AppIdentity(environment: {'HOME': home, 'XDG_DATA_HOME': '$home/data'}),
      systemData: const [],
      opener: (args) {
        calls.add(args);
        return true;
      },
    );
  });
  tearDown(() => Directory(home).deleteSync(recursive: true));
  String program(String name) {
    final path = '$home/.local/bin/$name';
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/false\n');
    expect(Process.runSync('/usr/bin/chmod', ['700', path]).exitCode, 0);
    return path;
  }

  File entry(String id, String name, String command) =>
      File('$apps/$id.desktop')..writeAsStringSync(
        '[Desktop Entry]\nType=Application\nName=$name\nExec=$command\n',
      );
  bool installed(String id) =>
      (service.list({})['clients'] as List).singleWhere(
            (r) => r['id'] == id,
          )['installed']
          as bool;
  bool open(String id, [String target = 'desktop']) =>
      service.launch(
            {'id': id, 'target': target},
            authorizeApp: (command) {
              if (denied.contains(command)) throw StateError('Denied');
            },
          )['opened']
          as bool;

  test('companions use only installed fixed programs and recheck on click', () {
    const id = 'maprisma-llm-monitor';
    final path = program(id);
    final app = File(
      '$home/.local/lib/maprisma-playground/maprisma-playground',
    );
    app.parent.createSync(recursive: true);
    File(program('maprisma-playground')).renameSync(app.path);
    expect(
      service.list({})['companions'],
      containsAll([id, 'maprisma-playground']),
    );
    expect(open(id, 'companion'), isTrue);
    expect(open('maprisma-playground', 'companion'), isTrue);
    expect(calls, [
      [path, '--window'],
      [app.path],
    ]);
    File(path).deleteSync();
    Link(path).createSync('/usr/bin/true');
    expect(open(id, 'companion'), isFalse);
    expect(() => open('../other', 'companion'), throwsFormatException);
    expect(() => open(id, 'web'), throwsFormatException);
    expect(calls, hasLength(2));
  });

  test('web launch only uses fixed URLs and requires an explicit request', () {
    const links = {
      'codex': 'https://chatgpt.com/codex',
      'chatgpt': 'https://chatgpt.com/',
      'claude': 'https://claude.ai/',
    };
    for (final id in links.keys) {
      expect(installed(id), isFalse);
      expect(open(id), isFalse);
    }
    expect(calls, isEmpty);
    for (final e in links.entries) {
      expect(open(e.key, 'web'), isTrue);
      expect(calls.last, ['/usr/bin/gio', 'open', e.value]);
    }
  });
  test(
    'only an explicit Codex registration enables the combined ChatGPT app',
    () {
      final path = program('chatgpt');
      final file = entry('chatgpt', 'ChatGPT', '$path %U');
      expect(installed('chatgpt'), isTrue);
      expect(installed('codex'), isFalse);
      file.writeAsStringSync(
        'MimeType=x-scheme-handler/codex;text/csv;\n',
        mode: FileMode.append,
      );
      final rows = service.list({})['clients'] as List;
      expect(
        rows.singleWhere((r) => r['id'] == 'codex')['shared_app'],
        'ChatGPT',
      );
      expect(open('codex'), isTrue);
      expect(open('chatgpt'), isTrue);
      for (final args in calls) {
        expect(args, ['/usr/bin/gio', 'launch', file.path]);
      }
      final separate = entry(
        'codex-desktop',
        'Codex',
        program('codex-desktop'),
      );
      expect(open('codex'), isTrue);
      expect(calls.last.last, separate.path);
    },
  );
  test('desktop rules also cover the app behind an alias', () {
    entry('claude-desktop', 'Claude', program('claude-desktop'));
    entry(
      'chatgpt',
      'ChatGPT',
      "${program('chatgpt')} %U\nMimeType=x-scheme-handler/codex;",
    );
    denied.addAll(['claude-desktop', 'chatgpt']);
    expect(() => open('claude'), throwsStateError);
    expect(() => open('codex'), throwsStateError);
    expect(calls, isEmpty);
    // A standalone Codex install and website links do not launch those apps.
    entry('codex-desktop', 'Codex', program('codex-desktop'));
    expect(open('codex'), isTrue);
    expect(open('codex', 'web'), isTrue);
    expect(open('claude', 'web'), isTrue);
    expect(calls, hasLength(3));
  });
  test('reject arbitrary parameters', () {
    expect(() => service.list({'path': '/tmp'}), throwsFormatException);
    expect(() => open('unknown', 'web'), throwsFormatException);
    expect(() => open('claude', 'https://example.org'), throwsFormatException);
    expect(
      () => service.launch({
        'id': 'codex',
        'target': 'web',
        'url': 'other',
      }, authorizeApp: (_) {}),
      throwsFormatException,
    );
    expect(calls, isEmpty);
  });
  test('discover native desktop launchers and revalidate on click', () {
    for (final e in {
      'codex': 'Codex',
      'chatgpt': 'ChatGPT',
      'claude': 'Claude',
    }.entries) {
      final id = e.key;
      final file = entry(
        '$id-desktop',
        e.value,
        '"${program('$id-desktop')}" %U',
      );
      expect(installed(id), isTrue);
      expect(open(id), isTrue);
      expect(calls.last, ['/usr/bin/gio', 'launch', file.path]);
      file.deleteSync();
      expect(open(id), isFalse);
    }
    expect(calls, hasLength(3));
  });
  test('packaged desktop IDs use the main action and ignore secondary actions', () {
    final path = program('claude-desktop');
    final file = entry(
      'com.anthropic.Claude',
      'Claude',
      '$path %U\nActions=NewChat;\n\n[Desktop Action NewChat]\nName=New Chat\nExec=$path "claude://example"',
    );
    expect(open('claude'), isTrue);
    expect(calls.single, ['/usr/bin/gio', 'launch', file.path]);
    entry(
      'com.anthropic.Claude',
      'Claude',
      '$path %U\n[Desktop Entry]\nExec=sh',
    );
    expect(open('claude'), isFalse);
    entry(
      'com.anthropic.Claude',
      'Claude',
      '$path %U\nX-Flatpak=com.example.Other',
    );
    expect(open('claude'), isFalse);
    entry(
      'com.anthropic.Claude',
      'Claude',
      '/usr/bin/flatpak run --command=sh com.anthropic.Claude\nX-Flatpak=com.anthropic.Claude',
    );
    expect(open('claude'), isFalse);
    expect(calls, hasLength(1));
  });
  test(
    'reject untrusted and oversized desktop entries and missing binaries',
    () {
      final safe = program('codex-desktop');
      final file = entry('codex', 'Codex', safe);
      expect(installed('codex'), isTrue);
      file.writeAsStringSync('#' * 65536, mode: FileMode.append);
      expect(installed('codex'), isFalse);
      entry('codex', 'Codex', safe);
      Process.runSync('/usr/bin/chmod', ['777', safe]);
      expect(open('codex'), isFalse);
      File(safe).deleteSync();
      expect(open('codex'), isFalse);
      expect(calls, isEmpty);
    },
  );
  test('reject CLI, browser, redirects, shell syntax and hidden entries', () {
    final safe = program('claude-desktop');
    entry('claude-code-url-handler', 'Claude', safe);
    for (final cmd in [
      program('claude'),
      'chromium --app=https://claude.ai',
      'sh -c $safe',
      '$safe; touch pwned',
      '$safe --flag',
      '$safe %u %u',
      '$safe\nExec=/bin/sh',
      '$safe\nTerminal=true',
      '$safe\nNoDisplay=true',
      '$safe\nHidden=true',
      '$safe\nDBusActivatable=true',
    ]) {
      entry('claude', 'Claude', cmd);
      expect(open('claude'), isFalse, reason: cmd);
    }
    expect(calls, isEmpty);
  });
  test('reject symlinked entries and insecure permissions', () {
    final file = entry('claude', 'Claude', program('claude-desktop'));
    final renamed = file.renameSync('$home/other');
    Link(file.path).createSync(renamed.path);
    expect(open('claude'), isFalse);
    Link(file.path).deleteSync();
    renamed.renameSync(file.path);
    for (final path in [file.path, apps]) {
      Process.runSync('/usr/bin/chmod', ['777', path]);
      expect(open('claude'), isFalse);
      Process.runSync('/usr/bin/chmod', ['700', path]);
    }
    expect(calls, isEmpty);
  });
}
