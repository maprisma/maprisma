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

  test(
    'createWorktree, mergeWorktree, conflict abort, and removeWorktree',
    () async {
      final wtDir = '${Directory(repo).parent.path}/wt-one';
      final wt = await git.createWorktree(
        repo,
        wtDir,
        'maprisma/1234abcd',
        env,
      );
      expect(wt['branch'], 'maprisma/1234abcd');
      expect(Directory(wtDir).existsSync(), isTrue);

      File('$wtDir/tracked.txt').writeAsStringSync('from worktree\n');
      File('$wtDir/wt_only.txt').writeAsStringSync('new file\n');

      // Dirty primary checkout refuses mergeWorktree.
      File('$repo/tracked.txt').writeAsStringSync('dirty primary\n');
      await expectLater(
        git.mergeWorktree(repo, wtDir, 'maprisma/1234abcd', env),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_dirty_base',
          ),
        ),
      );

      // Clean primary checkout allows clean merge and removes worktree.
      File('$repo/tracked.txt').writeAsStringSync('hello\n');
      final merged = await git.mergeWorktree(
        repo,
        wtDir,
        'maprisma/1234abcd',
        env,
        commitMessage: 'Merge isolated work',
      );
      expect(merged['merged'], isTrue);
      expect(File('$repo/wt_only.txt').readAsStringSync(), 'new file\n');
      expect(File('$repo/tracked.txt').readAsStringSync(), 'from worktree\n');
      expect(Directory(wtDir).existsSync(), isFalse);

      // Conflict in worktree aborts merge cleanly and preserves main checkout.
      final wtDir2 = '${Directory(repo).parent.path}/wt-two';
      await git.createWorktree(repo, wtDir2, 'maprisma/deadbeef', env);
      File('$wtDir2/tracked.txt').writeAsStringSync('worktree side\n');
      File('$repo/tracked.txt').writeAsStringSync('main side\n');
      _git(repo, ['add', 'tracked.txt']);
      _git(repo, ['commit', '-m', 'Main side change']);
      await expectLater(
        git.mergeWorktree(repo, wtDir2, 'maprisma/deadbeef', env),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_merge_conflict',
          ),
        ),
      );
      expect(File('$repo/tracked.txt').readAsStringSync(), 'main side\n');
      await git.removeWorktree(repo, wtDir2, 'maprisma/deadbeef', env);
      expect(Directory(wtDir2).existsSync(), isFalse);

      // createWorktree rejects a dirty primary checkout.
      File('$repo/tracked.txt').writeAsStringSync('dirty checkout\n');
      await expectLater(
        git.createWorktree(
          repo,
          '${Directory(repo).parent.path}/wt-dirty',
          'maprisma/11223344',
          env,
        ),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_dirty_base',
          ),
        ),
      );
      File('$repo/tracked.txt').writeAsStringSync('main side\n');

      // mergeWorktree verifies both primary base branch and worktree branch.
      final wtDir3 = '${Directory(repo).parent.path}/wt-branch';
      final wt3 = await git.createWorktree(
        repo,
        wtDir3,
        'maprisma/cafe0001',
        env,
      );
      File('$wtDir3/tracked.txt').writeAsStringSync('branch check\n');
      await git.commit(wtDir3, 'Commit in wt', env);
      _git(repo, ['checkout', '-b', 'other-main']);
      await expectLater(
        git.mergeWorktree(
          repo,
          wtDir3,
          'maprisma/cafe0001',
          env,
          expectedBaseBranch: wt3['base_branch'] as String?,
        ),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_branch_changed',
          ),
        ),
      );
      _git(repo, ['checkout', 'main']);
      _git(wtDir3, ['checkout', '-b', 'stray-wt']);
      await expectLater(
        git.mergeWorktree(
          repo,
          wtDir3,
          'maprisma/cafe0001',
          env,
          expectedBaseBranch: wt3['base_branch'] as String?,
        ),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_branch_changed',
          ),
        ),
      );
      await git.removeWorktree(repo, wtDir3, 'maprisma/cafe0001', env);
    },
  );

  test('sanitizeEnvForTest, unsafe filters, and moved-HEAD discard', () async {
    final baseEnv = ProjectGit.sanitizeEnvForTest({
      'PATH': '/usr/bin',
      'HOME': temp.path,
      'USERPROFILE': r'C:\Users\dev',
      'SYSTEMROOT': r'C:\Windows',
      'APPDATA': r'C:\Users\dev\AppData\Roaming',
      'LOCALAPPDATA': r'C:\Users\dev\AppData\Local',
      'OPENAI_API_KEY': 'sk-secret',
      'SSH_AUTH_SOCK': '/tmp/agent.sock',
    });
    expect(baseEnv.containsKey('GIT_CONFIG_NOSYSTEM'), isFalse);
    expect(baseEnv['GIT_TERMINAL_PROMPT'], '0');
    expect(baseEnv.containsKey('OPENAI_API_KEY'), isFalse);
    expect(baseEnv.containsKey('SSH_AUTH_SOCK'), isFalse);
    final pushEnv = ProjectGit.sanitizeEnvForTest(
      {'PATH': '/usr/bin', 'SSH_AUTH_SOCK': '/tmp/agent.sock'},
      push: true,
    );
    expect(pushEnv['SSH_AUTH_SOCK'], '/tmp/agent.sock');

    // Moved HEAD after base snapshot is refused by discard without losing commits.
    final cleanSnap = git.snapshotSync(repo, environment: env);
    File('$repo/tracked.txt').writeAsStringSync('new commit\n');
    await git.commit(repo, 'Second commit', env);
    await expectLater(
      git.discard(repo, cleanSnap, env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_discard_head_moved',
        ),
      ),
    );
    expect(File('$repo/tracked.txt').readAsStringSync(), 'new commit\n');

    // Repository filters/commands are refused fail-closed.
    _git(repo, ['config', 'filter.evil.smudge', 'echo pwned']);
    expect(git.snapshotSync(repo, environment: env), {'is_git_repo': false});
    await expectLater(
      git.diff(repo, cleanSnap, environment: env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    await expectLater(
      git.createWorktree(
        repo,
        '${Directory(repo).parent.path}/wt-evil',
        'maprisma/deadbeef',
        env,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    _git(repo, ['config', '--unset', 'filter.evil.smudge']);

    // Custom merge drivers are also rejected.
    _git(repo, ['config', 'merge.evil.driver', 'sh -c pwn']);
    await expectLater(
      git.diff(repo, cleanSnap, environment: env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    _git(repo, ['config', '--unset', 'merge.evil.driver']);

    // Unrelated checkout at worktreePath is refused by mergeWorktree and never deleted by removeWorktree.
    final foreignDir = '${Directory(repo).parent.path}/foreign-repo';
    Directory(foreignDir).createSync();
    _git(foreignDir, ['init', '-b', 'maprisma/1234abcd']);
    _git(foreignDir, ['config', 'user.name', 'Test User']);
    _git(foreignDir, ['config', 'user.email', 'test@example.com']);
    File('$foreignDir/foreign.txt').writeAsStringSync('keep\n');
    _git(foreignDir, ['add', 'foreign.txt']);
    _git(foreignDir, ['commit', '-m', 'Foreign']);
    await expectLater(
      git.mergeWorktree(repo, foreignDir, 'maprisma/1234abcd', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unavailable',
        ),
      ),
    );
    await git.removeWorktree(repo, foreignDir, 'maprisma/1234abcd', env);
    expect(File('$foreignDir/foreign.txt').existsSync(), isTrue);
  });
}
