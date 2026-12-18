import 'dart:io';

import 'package:maprisma_core/src/features/project_git.dart';
import 'package:maprisma_core/src/protocol.dart';
import 'package:test/test.dart';

void _git(String cwd, List<String> args) {
  final res = Process.runSync(
    'git',
    args,
    workingDirectory: cwd,
    environment: {
      'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
      'HOME': Platform.environment['HOME'] ?? '/tmp',
      'GIT_AUTHOR_NAME': 'Test User',
      'GIT_AUTHOR_EMAIL': 'test@example.com',
      'GIT_COMMITTER_NAME': 'Test User',
      'GIT_COMMITTER_EMAIL': 'test@example.com',
    },
    includeParentEnvironment: false,
    runInShell: false,
  );
  if (res.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${res.stderr}');
  }
}

void main() {
  const git = ProjectGit();
  late Directory temp;
  late String repo;
  late Map<String, String> env;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('maprisma-project-git-');
    repo = '${temp.path}/repo';
    Directory(repo).createSync();
    env = {
      'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
      'HOME': temp.path,
      'GIT_AUTHOR_NAME': 'Test User',
      'GIT_AUTHOR_EMAIL': 'test@example.com',
      'GIT_COMMITTER_NAME': 'Test User',
      'GIT_COMMITTER_EMAIL': 'test@example.com',
    };
    _git(repo, ['init', '-b', 'main']);
    _git(repo, ['config', 'user.name', 'Test User']);
    _git(repo, ['config', 'user.email', 'test@example.com']);
    File('$repo/tracked.txt').writeAsStringSync('hello\n');
    _git(repo, ['add', 'tracked.txt']);
    _git(repo, ['commit', '-m', 'Initial']);
  });

  tearDown(() => temp.deleteSync(recursive: true));

  test('snapshotSync detects non-git and clean/dirty git repos', () {
    final outside = Directory('${temp.path}/plain')..createSync();
    expect(git.snapshotSync(outside.path, environment: env), {
      'is_git_repo': false,
    });

    final clean = git.snapshotSync(repo, environment: env);
    expect(clean['is_git_repo'], isTrue);
    expect(clean['git_branch'], 'main');
    expect(clean['base_dirty'], isFalse);
    expect(clean['base_commit'], matches(RegExp(r'^[0-9a-f]{40}$')));

    File('$repo/tracked.txt').writeAsStringSync('changed\n');
    final dirty = git.snapshotSync(repo, environment: env);
    expect(dirty['base_dirty'], isTrue);
  });

  test(
    'diff lists modified files, untracked files, and commits since base',
    () async {
      final snap = git.snapshotSync(repo, environment: env);
      File('$repo/tracked.txt').writeAsStringSync('hello\nagent line\n');
      File('$repo/new_file.txt').writeAsStringSync('new content\n');

      final d1 = await git.diff(repo, snap, environment: env);
      expect(d1['is_git_repo'], isTrue);
      expect(d1['branch'], 'main');
      expect(
        d1['files'],
        containsAll([
          {'status': ' M', 'path': 'tracked.txt'},
          {'status': '??', 'path': 'new_file.txt'},
        ]),
      );
      expect(d1['diff'], contains('+agent line'));

      final committed = await git.commit(repo, 'Agent feature commit', env);
      expect(committed['commit'], matches(RegExp(r'^[0-9a-f]{40}$')));

      final d2 = await git.diff(repo, snap, environment: env);
      expect(
        (d2['commits_since_base'] as List).single['subject'],
        'Agent feature commit',
      );
      expect(d2['files'], isEmpty);
    },
  );

  test(
    'discard restores clean base and refuses dirty base or branch change',
    () async {
      final cleanSnap = git.snapshotSync(repo, environment: env);
      File('$repo/tracked.txt').writeAsStringSync('dirty edit\n');
      File('$repo/untracked.txt').writeAsStringSync('temp\n');

      await git.discard(repo, cleanSnap, env);
      expect(File('$repo/tracked.txt').readAsStringSync(), 'hello\n');
      expect(File('$repo/untracked.txt').existsSync(), isFalse);

      final dirtySnap = {...cleanSnap, 'base_dirty': true};
      await expectLater(
        git.discard(repo, dirtySnap, env),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_dirty_base',
          ),
        ),
      );

      _git(repo, ['checkout', '-b', 'feature']);
      await expectLater(
        git.discard(repo, cleanSnap, env),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_branch_changed',
          ),
        ),
      );
    },
  );

  test('discard refuses subfolder inside a parent git repository', () async {
    final sub = Directory('$repo/sub')..createSync();
    final subSnap = git.snapshotSync(sub.path, environment: env);
    await expectLater(
      git.discard(sub.path, subSnap, env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unavailable',
        ),
      ),
    );
  });

  test('commit validates message and refuses empty working tree', () async {
    await expectLater(git.commit(repo, '   ', env), throwsFormatException);
    await expectLater(
      git.commit(repo, 'Nothing here', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_nothing_to_commit',
        ),
      ),
    );
  });

  test('commit refuses subfolder and bypasses repository hooks', () async {
    final sub = Directory('$repo/sub')..createSync();
    File('${sub.path}/a.txt').writeAsStringSync('sub change\n');
    await expectLater(
      git.commit(sub.path, 'Should refuse subfolder', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unavailable',
        ),
      ),
    );

    // Failing repository pre-commit hook must not execute during host commit.
    final hook = File('$repo/.git/hooks/pre-commit')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\nexit 42\n');
    Process.runSync('chmod', ['+x', hook.path]);
    final res = await git.commit(repo, 'Safe commit bypassing hook', env);
    expect(res['commit'], matches(RegExp(r'^[0-9a-f]{40}$')));
  });
}
