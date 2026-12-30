import 'dart:convert';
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
    if (Platform.isWindows) _git(repo, ['config', 'core.longpaths', 'true']);
    _git(repo, ['config', 'core.autocrlf', 'false']);
    _git(repo, ['config', 'user.name', 'Test User']);
    _git(repo, ['config', 'user.email', 'test@example.com']);
    File('$repo/tracked.txt').writeAsStringSync('hello\n');
    _git(repo, ['add', 'tracked.txt']);
    _git(repo, ['commit', '-m', 'Initial']);
  });

  tearDown(() => temp.deleteSync(recursive: true));

  test(
    'a local text converter is refused even under the Windows system driver name',
    () async {
      final snapshot = git.snapshotSync(repo, environment: env);
      expect(snapshot['is_git_repo'], true);
      _git(repo, ['config', 'diff.astextplain.textconv', 'astextplain']);
      expect(git.snapshotSync(repo, environment: env), {'is_git_repo': false});
      await expectLater(
        git.diff(repo, snapshot, environment: env),
        throwsA(
          isA<ServiceError>().having(
            (e) => e.code,
            'code',
            'project_git_unsafe_filters',
          ),
        ),
      );
    },
  );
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
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', hook.path]);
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
    expect(baseEnv['GIT_ALLOW_PROTOCOL'], 'none');
    expect(baseEnv.containsKey('OPENAI_API_KEY'), isFalse);
    expect(baseEnv.containsKey('SSH_AUTH_SOCK'), isFalse);
    final pushEnv = ProjectGit.sanitizeEnvForTest({
      'PATH': '/usr/bin',
      'SSH_AUTH_SOCK': '/tmp/agent.sock',
    }, push: true);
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

    // mergeWorktree preserves local ignored files on both fast-forward and 3-way merges.
    File(
      '$repo/.gitignore',
    ).writeAsStringSync('local.secret\nunrelated.cache\n');
    await git.commit(repo, 'Add gitignore', env);
    File('$repo/local.secret').writeAsStringSync('keep local ignored\n');
    File('$repo/unrelated.cache').writeAsStringSync('keep cache\n');
    final wtIgn = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-ignore',
      'maprisma/feedface',
      env,
    );
    File(
      '${wtIgn['path']}/local.secret',
    ).writeAsStringSync('incoming tracked\n');
    _git(wtIgn['path'] as String, ['add', '-f', 'local.secret']);
    _git(wtIgn['path'] as String, ['commit', '-m', 'Force-track ignored name']);
    await expectLater(
      git.mergeWorktree(
        repo,
        wtIgn['path'] as String,
        'maprisma/feedface',
        env,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_merge_conflict',
        ),
      ),
    );
    expect(
      File('$repo/local.secret').readAsStringSync(),
      'keep local ignored\n',
    );
    expect(File('$repo/.git/MERGE_HEAD').existsSync(), isFalse);
    expect(Directory(wtIgn['path'] as String).existsSync(), isTrue);

    File('$repo/base_advance.txt').writeAsStringSync('base\n');
    await git.commit(repo, 'Advance base', env);
    await expectLater(
      git.mergeWorktree(
        repo,
        wtIgn['path'] as String,
        'maprisma/feedface',
        env,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_merge_conflict',
        ),
      ),
    );
    expect(
      File('$repo/local.secret').readAsStringSync(),
      'keep local ignored\n',
    );
    expect(File('$repo/.git/MERGE_HEAD').existsSync(), isFalse);
    expect(Directory(wtIgn['path'] as String).existsSync(), isTrue);
    await git.removeWorktree(
      repo,
      wtIgn['path'] as String,
      'maprisma/feedface',
      env,
    );

    // Unrelated local ignored files do not block clean non-colliding merges.
    final wtClean = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-clean',
      'maprisma/cafef00d',
      env,
    );
    File('${wtClean['path']}/safe_feature.txt').writeAsStringSync('ok\n');
    final merged = await git.mergeWorktree(
      repo,
      wtClean['path'] as String,
      'maprisma/cafef00d',
      env,
    );
    expect(merged['merged'], isTrue);
    expect(File('$repo/unrelated.cache').readAsStringSync(), 'keep cache\n');
    expect(File('$repo/safe_feature.txt').readAsStringSync(), 'ok\n');

    // Base deletes tracked file, user recreates it ignored; unrelated wt change merges cleanly.
    File('$repo/deleted_by_base.txt').writeAsStringSync('v1\n');
    await git.commit(repo, 'Track deleted_by_base', env);
    final wtDel = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-del',
      'maprisma/11112222',
      env,
    );
    File('${wtDel['path']}/feature2.txt').writeAsStringSync('wt2\n');
    _git(repo, ['rm', 'deleted_by_base.txt']);
    File('$repo/.gitignore').writeAsStringSync(
      'local.secret\nunrelated.cache\ndeleted_by_base.txt\ncfg/local.tmp\n',
    );
    await git.commit(repo, 'Base deletes tracked file', env);
    File('$repo/deleted_by_base.txt').writeAsStringSync('user ignored\n');
    final mergedDel = await git.mergeWorktree(
      repo,
      wtDel['path'] as String,
      'maprisma/11112222',
      env,
    );
    expect(mergedDel['merged'], isTrue);
    expect(
      File('$repo/deleted_by_base.txt').readAsStringSync(),
      'user ignored\n',
    );
    expect(File('$repo/feature2.txt').readAsStringSync(), 'wt2\n');

    // Tracked file -> dir/file and dir/file -> file conversions succeed cleanly.
    File('$repo/cfg').writeAsStringSync('plain\n');
    await git.commit(repo, 'Add plain cfg', env);
    final wtF2d = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-f2d',
      'maprisma/22223333',
      env,
    );
    _git(wtF2d['path'] as String, ['rm', 'cfg']);
    Directory('${wtF2d['path']}/cfg').createSync();
    File('${wtF2d['path']}/cfg/defaults').writeAsStringSync('dir mode\n');
    final mergedF2d = await git.mergeWorktree(
      repo,
      wtF2d['path'] as String,
      'maprisma/22223333',
      env,
    );
    expect(mergedF2d['merged'], isTrue);
    expect(File('$repo/cfg/defaults').readAsStringSync(), 'dir mode\n');

    final wtD2f = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-d2f',
      'maprisma/33334444',
      env,
    );
    _git(wtD2f['path'] as String, ['rm', '-r', 'cfg']);
    File('${wtD2f['path']}/cfg').writeAsStringSync('back to file\n');
    final mergedD2f = await git.mergeWorktree(
      repo,
      wtD2f['path'] as String,
      'maprisma/33334444',
      env,
    );
    expect(mergedD2f['merged'], isTrue);
    expect(File('$repo/cfg').readAsStringSync(), 'back to file\n');

    // Tracked directory containing ignored file blocks dir -> file replacement.
    _git(repo, ['rm', 'cfg']);
    Directory('$repo/cfg').createSync();
    File('$repo/cfg/tracked').writeAsStringSync('t\n');
    await git.commit(repo, 'Cfg dir with tracked child', env);
    File('$repo/cfg/local.tmp').writeAsStringSync('keep cfg tmp\n');
    final wtBlock = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-block',
      'maprisma/44445555',
      env,
    );
    _git(wtBlock['path'] as String, ['rm', '-r', 'cfg']);
    File('${wtBlock['path']}/cfg').writeAsStringSync('file wants cfg\n');
    await expectLater(
      git.mergeWorktree(
        repo,
        wtBlock['path'] as String,
        'maprisma/44445555',
        env,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_merge_conflict',
        ),
      ),
    );
    expect(File('$repo/cfg/local.tmp').readAsStringSync(), 'keep cfg tmp\n');
    await git.removeWorktree(
      repo,
      wtBlock['path'] as String,
      'maprisma/44445555',
      env,
    );

    // Sibling ignored file inside cache/ does not block incoming cache/defaults.ini.
    File('$repo/.gitignore').writeAsStringSync(
      'local.secret\nunrelated.cache\ndeleted_by_base.txt\ncfg/local.tmp\ncache/\n',
    );
    await git.commit(repo, 'Ignore cache dir', env);
    Directory('$repo/cache').createSync();
    File('$repo/cache/local.db').writeAsStringSync('keep db\n');
    final wtSib = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-sib',
      'maprisma/55556666',
      env,
    );
    Directory('${wtSib['path']}/cache').createSync();
    File('${wtSib['path']}/cache/defaults.ini').writeAsStringSync('[ok]\n');
    _git(wtSib['path'] as String, ['add', '-f', 'cache/defaults.ini']);
    final mergedSib = await git.mergeWorktree(
      repo,
      wtSib['path'] as String,
      'maprisma/55556666',
      env,
    );
    expect(mergedSib['merged'], isTrue);
    expect(File('$repo/cache/local.db').readAsStringSync(), 'keep db\n');
    expect(File('$repo/cache/defaults.ini').readAsStringSync(), '[ok]\n');

    // Overridden branch.<base>.mergeOptions (--no-ff -Xours) passes consistently across merge-tree & merge.
    File('$repo/ours.txt').writeAsStringSync('line1\n');
    await git.commit(repo, 'Add ours.txt', env);
    final wtOurs = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-ours',
      'maprisma/66667777',
      env,
    );
    File('${wtOurs['path']}/ours.txt').writeAsStringSync('from wt\n');
    File('$repo/ours.txt').writeAsStringSync('from base\n');
    await git.commit(repo, 'Base edit ours.txt', env);
    _git(repo, [
      'config',
      '--local',
      'branch.main.mergeOptions',
      '--unsupported-placeholder',
    ]);
    _git(repo, [
      'config',
      '--local',
      '--add',
      'branch.main.mergeOptions',
      '--no-ff -Xours',
    ]);
    final mergedOurs = await git.mergeWorktree(
      repo,
      wtOurs['path'] as String,
      'maprisma/66667777',
      env,
    );
    expect(mergedOurs['merged'], isTrue);
    expect(File('$repo/ours.txt').readAsStringSync(), 'from base\n');

    // >240-char branch with --ff overriding merge.ff=false preserves 1-parent fast-forward.
    final longBranch = 'long-${'a' * 120}/${'b' * 124}';
    _git(repo, ['checkout', '-b', longBranch]);
    _git(repo, ['config', '--local', 'merge.ff', 'false']);
    _git(repo, [
      'config',
      '--local',
      'branch.$longBranch.mergeOptions',
      '--ff',
    ]);
    final wtFf = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-ff',
      'maprisma/77778888',
      env,
    );
    File('${wtFf['path']}/ff_long.txt').writeAsStringSync('fast-forward\n');
    final mergedFf = await git.mergeWorktree(
      repo,
      wtFf['path'] as String,
      'maprisma/77778888',
      env,
    );
    expect(mergedFf['merged'], isTrue);
    expect(File('$repo/ff_long.txt').readAsStringSync(), 'fast-forward\n');

    // External merge driver must never execute in merge-tree or merge during mergeWorktree.
    File('$repo/.gitattributes').writeAsStringSync('conflict.txt merge=evil\n');
    File('$repo/conflict.txt').writeAsStringSync('base\n');
    await git.commit(repo, 'Add merge attr', env);
    final wtDrv = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-drv',
      'maprisma/88889999',
      env,
    );
    File('${wtDrv['path']}/conflict.txt').writeAsStringSync('wt\n');
    await git.commit(wtDrv['path'] as String, 'Edit conflict in wt', env);
    File('$repo/conflict.txt').writeAsStringSync('main\n');
    await git.commit(repo, 'Edit conflict in main', env);
    // Git config interprets backslashes as escapes, including inside
    // filter commands. Use Git's spelling for native Windows paths.
    final gitTemp = Platform.isWindows
        ? temp.path.replaceAll(r'\', '/')
        : temp.path;
    final markerDrv = '$gitTemp/drv.ran';
    _git(repo, [
      'config',
      '--local',
      'merge.evil.driver',
      'sh -c "touch $markerDrv; exit 0"',
    ]);
    await expectLater(
      git.mergeWorktree(
        repo,
        wtDrv['path'] as String,
        'maprisma/88889999',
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
    expect(File(markerDrv).existsSync(), isFalse);
    _git(repo, ['config', '--local', '--unset', 'merge.evil.driver']);
    await git.removeWorktree(
      repo,
      wtDrv['path'] as String,
      'maprisma/88889999',
      env,
    );

    // Config-defined hooks (hook.<name>.command) bypass core.hooksPath and must be refused across commit, mergeWorktree, push, and discard.
    final wtHook = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-hook',
      'maprisma/99990000',
      env,
    );
    File('${wtHook['path']}/wt_h.txt').writeAsStringSync('wt hook\n');
    File('$repo/main_h.txt').writeAsStringSync('main hook\n');
    final markerHook = '$gitTemp/hook.ran';
    _git(repo, ['config', '--local', 'hook.evil.event', 'pre-commit']);
    _git(repo, ['config', '--local', '--add', 'hook.evil.event', 'pre-push']);
    _git(repo, [
      'config',
      '--local',
      '--add',
      'hook.evil.event',
      'reference-transaction',
    ]);
    _git(repo, [
      'config',
      '--local',
      'hook.evil.command',
      'sh -c "touch $markerHook; exit 0"',
    ]);
    await expectLater(
      git.commit(repo, 'Hook commit check', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    await expectLater(
      git.mergeWorktree(
        repo,
        wtHook['path'] as String,
        'maprisma/99990000',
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
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    await expectLater(
      git.removeWorktree(
        repo,
        wtHook['path'] as String,
        'maprisma/99990000',
        env,
        strict: true,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    expect(File(markerHook).existsSync(), isFalse);
    expect(Directory(wtHook['path'] as String).existsSync(), isTrue);
    _git(repo, ['config', '--local', '--unset-all', 'hook.evil.event']);
    _git(repo, ['config', '--local', '--unset', 'hook.evil.command']);
    await git.removeWorktree(
      repo,
      wtHook['path'] as String,
      'maprisma/99990000',
      env,
    );

    // Local gpg.program still allows snapshotSync and diff (--no-show-signature on a signed-header commit),
    // while refusing commit & mergeWorktree.
    final snapBeforeGpg = git.snapshotSync(repo, environment: env);
    File('$repo/signed_commit.txt').writeAsStringSync('signed body\n');
    await git.commit(repo, 'Unsigned base before gpgsig', env);
    final markerGpg = '$gitTemp/gpg.ran';
    final gpgStub = '$gitTemp/fake_gpg.sh';
    if (!Platform.isWindows) {
      final treeRes = Process.runSync('git', [
        'rev-parse',
        'HEAD^{tree}',
      ], workingDirectory: repo);
      final parentRes = Process.runSync('git', [
        'rev-parse',
        'HEAD',
      ], workingDirectory: repo);
      final rawCommit =
          'tree ${'${treeRes.stdout}'.trim()}\nparent ${'${parentRes.stdout}'.trim()}\n'
          'author Test User <test@example.com> 1700000000 +0000\n'
          'committer Test User <test@example.com> 1700000000 +0000\n'
          'gpgsig -----BEGIN PGP SIGNATURE-----\n \n iQEzBAABCAAdFiEE\n -----END PGP SIGNATURE-----\n\n'
          'Signed commit\n';
      final proc = await Process.start('git', [
        'hash-object',
        '-t',
        'commit',
        '-w',
        '--stdin',
      ], workingDirectory: repo);
      proc.stdin.write(rawCommit);
      await proc.stdin.close();
      final sha = await utf8.decodeStream(proc.stdout);
      expect(await proc.exitCode, 0);
      _git(repo, ['update-ref', 'HEAD', sha.trim()]);
      File(gpgStub).writeAsStringSync('#!/bin/sh\ntouch $markerGpg\nexit 0\n');
      Process.runSync('chmod', ['+x', gpgStub]);
      _git(repo, ['config', '--local', 'log.showSignature', 'true']);
      _git(repo, ['config', '--local', 'gpg.program', gpgStub]);
    } else {
      _git(repo, ['config', '--local', 'log.showSignature', 'true']);
      _git(repo, ['config', '--local', 'gpg.program', 'cmd /c exit 1']);
    }
    final snapGpg = git.snapshotSync(repo, environment: env);
    expect(snapGpg['is_git_repo'], isTrue);
    final diffGpg = await git.diff(repo, snapBeforeGpg, environment: env);
    expect(diffGpg['is_git_repo'], isTrue);
    expect(File(markerGpg).existsSync(), isFalse);
    await expectLater(
      git.commit(repo, 'GPG commit check', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    _git(repo, ['config', '--local', '--unset', 'gpg.program']);
    _git(repo, ['config', '--local', '--unset', 'log.showSignature']);

    // Local credential helper and remote.receivepack are rejected on push while allowing diff.
    _git(repo, [
      'config',
      '--local',
      'credential.https://example.com.helper',
      '!echo pwned',
    ]);
    expect(
      (await git.diff(repo, cleanSnap, environment: env))['is_git_repo'],
      isTrue,
    );
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    _git(repo, [
      'config',
      '--local',
      '--unset',
      'credential.https://example.com.helper',
    ]);
    _git(repo, [
      'config',
      '--local',
      'remote.origin.receivepack',
      'sh -c "echo pwned"',
    ]);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    _git(repo, ['config', '--local', '--unset', 'remote.origin.receivepack']);

    // Unregistered directory and non-git base fail strict removeWorktree.
    final markerExt = '$gitTemp/ext_push.ran';
    final curBr =
        '${Process.runSync('git', ['symbolic-ref', '--short', 'HEAD'], workingDirectory: repo).stdout}'
            .trim();
    _git(repo, [
      'remote',
      'add',
      'evil_ext',
      'ext::sh -c "touch $markerExt; exit 1" #',
    ]);
    _git(repo, ['config', '--local', 'branch.$curBr.remote', 'evil_ext']);
    _git(repo, [
      'config',
      '--local',
      'branch.$curBr.merge',
      'refs/heads/$curBr',
    ]);
    _git(repo, ['config', '--local', 'protocol.ext.allow', 'always']);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('not allowed'),
            ),
      ),
    );
    expect(File(markerExt).existsSync(), isFalse);
    _git(repo, ['config', '--local', '--unset', 'protocol.ext.allow']);
    _git(repo, ['config', '--local', 'remote.evil_ext.mirror', 'true']);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('mirror'),
            ),
      ),
    );
    _git(repo, ['config', '--local', '--unset', 'remote.evil_ext.mirror']);
    _git(repo, ['config', '--local', 'push.default', 'nothing']);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('nothing'),
            ),
      ),
    );
    _git(repo, ['config', '--local', 'push.default', 'matching']);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('matching'),
            ),
      ),
    );
    _git(repo, ['config', '--local', 'push.default', 'simple']);
    _git(repo, ['config', '--local', '--unset', 'branch.$curBr.merge']);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('upstream'),
            ),
      ),
    );
    _git(repo, ['config', '--local', 'branch.$curBr.pushRemote', 'evil_ext']);
    _git(repo, [
      'config',
      '--local',
      'branch.$curBr.merge',
      'refs/heads/other',
    ]);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('push.default'),
            ),
      ),
    );
    _git(repo, [
      'config',
      '--local',
      '--add',
      'branch.$curBr.merge',
      'refs/heads/$curBr',
    ]);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('multiple'),
            ),
      ),
    );
    _git(repo, ['config', '--local', '--unset-all', 'branch.$curBr.merge']);
    _git(repo, ['config', '--local', '--unset', 'branch.$curBr.remote']);
    _git(repo, ['config', '--local', '--unset', 'branch.$curBr.pushRemote']);
    _git(repo, ['config', '--local', '--unset', 'push.default']);
    _git(repo, ['config', '--local', 'push.default', 'upstream']);
    _git(repo, [
      'remote',
      'add',
      'fork_ext',
      'ext::sh -c "touch $markerExt; exit 1" #',
    ]);
    _git(repo, ['config', '--local', 'branch.$curBr.remote', 'evil_ext']);
    _git(repo, ['config', '--local', 'branch.$curBr.pushRemote', 'fork_ext']);
    _git(repo, [
      'config',
      '--local',
      'branch.$curBr.merge',
      'refs/heads/$curBr',
    ]);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('upstream'),
            ),
      ),
    );
    expect(File(markerExt).existsSync(), isFalse);
    _git(repo, ['config', '--local', '--unset', 'branch.$curBr.pushRemote']);
    _git(repo, ['remote', 'remove', 'fork_ext']);
    _git(repo, ['config', '--local', '--unset', 'push.default']);
    _git(repo, [
      'config',
      '--local',
      'remote.evil_ext.push',
      'refs/heads/$curBr:refs/heads/review',
    ]);
    await expectLater(
      git.push(repo, env),
      throwsA(
        isA<ServiceError>()
            .having((e) => e.code, 'code', 'project_git_failed')
            .having(
              (e) => (e.reason ?? '').toLowerCase(),
              'reason',
              contains('refspec'),
            ),
      ),
    );
    _git(repo, ['config', '--local', '--unset', 'remote.evil_ext.push']);
    _git(repo, ['config', '--local', '--unset-all', 'branch.$curBr.merge']);
    _git(repo, ['config', '--local', '--unset', 'branch.$curBr.remote']);
    _git(repo, ['remote', 'remove', 'evil_ext']);

    // Occupied worktree path is rejected by createWorktree without removing existing files.
    final occupiedWt = '${Directory(repo).parent.path}/wt-occupied';
    Directory(occupiedWt).createSync();
    File('$occupiedWt/keep.txt').writeAsStringSync('keep\n');
    await expectLater(
      git.createWorktree(repo, occupiedWt, 'maprisma/1111aaaa-2222bbbb', env),
      throwsA(
        isA<ServiceError>().having((e) => e.code, 'code', 'project_git_failed'),
      ),
    );
    expect(File('$occupiedWt/keep.txt').readAsStringSync(), 'keep\n');
    Directory(occupiedWt).deleteSync(recursive: true);

    // Manually-deleted worktree dir still removes stale registration and branch on strict discard.
    final wtGone = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-gone',
      'maprisma/aaaa2222',
      env,
    );
    Directory(wtGone['path'] as String).deleteSync(recursive: true);
    await git.removeWorktree(
      repo,
      wtGone['path'] as String,
      'maprisma/aaaa2222',
      env,
      strict: true,
    );
    final brAfterGone = Process.runSync('git', [
      'show-ref',
      '--verify',
      '--quiet',
      'refs/heads/maprisma/aaaa2222',
    ], workingDirectory: repo);
    expect(brAfterGone.exitCode, 1);

    // Unregistered directory, non-git base, and branch mismatch fail strict removeWorktree.
    final wtBr = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-brmismatch',
      'maprisma/cafe0001',
      env,
    );
    File('${wtBr['path']}/user_edit.txt').writeAsStringSync('keep me\n');
    _git(wtBr['path'] as String, ['checkout', '-b', 'other-branch']);
    await expectLater(
      git.removeWorktree(
        repo,
        wtBr['path'] as String,
        'maprisma/cafe0001',
        env,
        strict: true,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_branch_changed',
        ),
      ),
    );
    expect(
      File('${wtBr['path']}/user_edit.txt').readAsStringSync(),
      'keep me\n',
    );
    _git(wtBr['path'] as String, ['checkout', 'maprisma/cafe0001']);
    await git.removeWorktree(
      repo,
      wtBr['path'] as String,
      'maprisma/cafe0001',
      env,
      strict: true,
    );

    final strayDir = '${Directory(repo).parent.path}/stray-wt';
    Directory(strayDir).createSync();
    await expectLater(
      git.removeWorktree(
        repo,
        strayDir,
        'maprisma/99991112',
        env,
        strict: true,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unavailable',
        ),
      ),
    );
    expect(Directory(strayDir).existsSync(), isTrue);
    final plainBase = '${Directory(repo).parent.path}/plain-base';
    Directory(plainBase).createSync();
    await expectLater(
      git.removeWorktree(
        plainBase,
        strayDir,
        'maprisma/99991112',
        env,
        strict: true,
      ),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unavailable',
        ),
      ),
    );

    // Locked worktree fails strict removeWorktree with project_git_failed and leaves directory intact.
    final wtLock = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-lock',
      'maprisma/99991111',
      env,
    );
    _git(repo, ['worktree', 'lock', wtLock['path'] as String]);
    await expectLater(
      git.removeWorktree(
        repo,
        wtLock['path'] as String,
        'maprisma/99991111',
        env,
        strict: true,
      ),
      throwsA(
        isA<ServiceError>().having((e) => e.code, 'code', 'project_git_failed'),
      ),
    );
    expect(Directory(wtLock['path'] as String).existsSync(), isTrue);
    _git(repo, ['worktree', 'unlock', wtLock['path'] as String]);
    await git.removeWorktree(
      repo,
      wtLock['path'] as String,
      'maprisma/99991111',
      env,
      strict: true,
    );
    expect(Directory(wtLock['path'] as String).existsSync(), isFalse);

    // Non-UTF8 subsection names are rejected even under UTF-8 env.
    if (!Platform.isWindows) {
      final cfgFile = File('$repo/.git/config');
      final origBytes = cfgFile.readAsBytesSync();
      cfgFile.writeAsBytesSync([
        ...origBytes,
        ...'[merge "bad'.codeUnits,
        0xff,
        ...'"]\n\tdriver = evil\n'.codeUnits,
      ]);
      try {
        await expectLater(
          git.diff(
            repo,
            cleanSnap,
            environment: {...env, 'LC_ALL': 'C.UTF-8', 'LANG': 'C.UTF-8'},
          ),
          throwsA(
            isA<ServiceError>().having(
              (e) => e.code,
              'code',
              'project_git_unsafe_filters',
            ),
          ),
        );
      } finally {
        cfgFile.writeAsBytesSync(origBytes);
      }
    }

    // createWorktree checks linked worktree config (--no-checkout) before checkout runs.
    final incCfg = '$gitTemp/wt_inc.cfg';
    final markerInc = '$gitTemp/smudge_inc.ran';
    File(
      incCfg,
    ).writeAsStringSync('[filter "incEvil"]\n\tsmudge = touch $markerInc\n');
    File('$repo/.gitattributes').writeAsStringSync('*.txt filter=incEvil\n');
    await git.commit(repo, 'Add incEvil attr', env);
    _git(repo, [
      'config',
      '--local',
      'includeIf.onbranch:maprisma/.path',
      incCfg,
    ]);
    final wtIncPath = '${Directory(repo).parent.path}/wt-inc';
    await expectLater(
      git.createWorktree(repo, wtIncPath, 'maprisma/aaaa1111', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    expect(File(markerInc).existsSync(), isFalse);
    expect(Directory(wtIncPath).existsSync(), isFalse);
    _git(repo, [
      'config',
      '--local',
      '--unset',
      'includeIf.onbranch:maprisma/.path',
    ]);

    // Ignored nested .gitattributes with global LFS filter fails closed before createWorktree or commit runs,
    // and mixed-case filter.LFS.* is always rejected even without .gitattributes.
    final globalLfsCfg = '$gitTemp/global_lfs.cfg';
    final globalCfg = '$gitTemp/.gitconfig';
    final markerLfs = '$gitTemp/lfs_branch.ran';
    File(
      globalCfg,
    ).writeAsStringSync('[filter "LFS"]\n\tsmudge = touch $markerLfs\n');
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
    File(globalLfsCfg).writeAsStringSync(
      '[filter "lfs"]\n\tsmudge = touch $markerLfs\n\tclean = touch $markerLfs\n',
    );
    File(globalCfg).writeAsStringSync(
      '[includeIf "onbranch:maprisma/"]\n\tpath = $globalLfsCfg\n',
    );
    File('$repo/.gitattributes').writeAsStringSync('*.dat filter=lfs\n');
    File('$repo/blob.dat').writeAsStringSync('lfs data\n');
    _git(repo, ['add', '.gitattributes', 'blob.dat']);
    _git(repo, ['commit', '-m', 'Add tracked lfs attrs and blob']);
    final wtLfsPath = '${Directory(repo).parent.path}/wt-lfs';
    await expectLater(
      git.createWorktree(repo, wtLfsPath, 'maprisma/bbbb2222', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    expect(File(markerLfs).existsSync(), isFalse);
    expect(Directory(wtLfsPath).existsSync(), isFalse);

    File('$repo/.gitattributes').writeAsStringSync('');
    File(
      '$repo/.gitignore',
    ).writeAsStringSync('nested/.gitattributes\n', mode: FileMode.append);
    Directory('$repo/nested').createSync();
    File('$repo/nested/.gitattributes').writeAsStringSync('*.bin filter=lfs\n');
    File('$repo/nested/blob.bin').writeAsStringSync('binary payload\n');
    _git(repo, ['add', '.gitattributes', '.gitignore', 'nested/blob.bin']);
    _git(repo, ['commit', '-m', 'Add ignored nested attrs and bin']);
    File(globalCfg).writeAsStringSync(
      '[filter "lfs"]\n\tsmudge = touch $markerLfs\n\tclean = touch $markerLfs\n',
    );
    File('$repo/nested/blob.bin').writeAsStringSync('modified payload\n');
    await expectLater(
      git.commit(repo, 'Should refuse raw LFS commit', env),
      throwsA(
        isA<ServiceError>().having(
          (e) => e.code,
          'code',
          'project_git_unsafe_filters',
        ),
      ),
    );
    expect(File(markerLfs).existsSync(), isFalse);
    File(globalCfg).deleteSync();
    // A system LFS installation still sees ignored attributes after the
    // fixture config is gone. Remove them before testing other sources.
    File('$repo/nested/.gitattributes').deleteSync();
    for (final path in ['nested/blob.bin', 'blob.dat']) {
      File('$repo/$path').deleteSync();
      _git(repo, ['checkout', '--', path]);
    }

    // Symlinked core.attributesFile containing filter=lfs fails closed under global LFS.
    if (!Platform.isWindows) {
      final symTarget = '$gitTemp/ext_lfs_attrs';
      final symLinkPath = '$gitTemp/ext_lfs_link';
      File(symTarget).writeAsStringSync('*.dat filter=lfs\n');
      Link(symLinkPath).createSync(symTarget);
      File('$repo/nested/.gitattributes').deleteSync();
      _git(repo, ['config', '--local', 'core.attributesFile', symLinkPath]);
      File(
        globalCfg,
      ).writeAsStringSync('[filter "lfs"]\n\tsmudge = touch $markerLfs\n');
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
      _git(repo, ['config', '--local', '--unset', 'core.attributesFile']);
      File(globalCfg).deleteSync();
    }

    // Staged index-only .gitattributes (absent from HEAD & working tree) still triggers global LFS check.
    Directory('$repo/idx_only').createSync();
    File(
      '$repo/idx_only/.gitattributes',
    ).writeAsStringSync('*.dat filter=lfs\n');
    _git(repo, ['add', 'idx_only/.gitattributes']);
    File('$repo/idx_only/.gitattributes').deleteSync();
    File(
      globalCfg,
    ).writeAsStringSync('[filter "lfs"]\n\tsmudge = touch $markerLfs\n');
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
    _git(repo, ['reset', 'HEAD', '--', 'idx_only/.gitattributes']);
    File(globalCfg).deleteSync();

    // Nested subdirectory project inherits root .gitattributes for LFS safety checks.
    Directory('$repo/sub_proj').createSync();
    File('$repo/.gitattributes').writeAsStringSync('*.dat filter=lfs\n');
    File(
      globalCfg,
    ).writeAsStringSync('[filter "lfs"]\n\tsmudge = touch $markerLfs\n');
    expect(git.snapshotSync('$repo/sub_proj', environment: env), {
      'is_git_repo': false,
    });
    File('$repo/.gitattributes').writeAsStringSync('');
    File(globalCfg).deleteSync();

    // Locked worktree is left intact (along with its branch) by removeWorktreeBestEffortSync even under unsafe config.
    final wtLockedSync = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-locked-sync',
      'maprisma/dddd4444',
      env,
    );
    _git(repo, ['worktree', 'lock', wtLockedSync['path'] as String]);
    git.removeWorktreeBestEffortSync(
      repo,
      wtLockedSync['path'] as String,
      'maprisma/dddd4444',
      env,
    );
    expect(Directory(wtLockedSync['path'] as String).existsSync(), isTrue);
    _git(repo, ['config', '--local', 'hook.evilLocked.command', 'echo pwned']);
    git.removeWorktreeBestEffortSync(
      repo,
      wtLockedSync['path'] as String,
      'maprisma/dddd4444',
      env,
    );
    await git.removeWorktree(
      repo,
      wtLockedSync['path'] as String,
      'maprisma/dddd4444',
      env,
      strict: false,
    );
    expect(Directory(wtLockedSync['path'] as String).existsSync(), isTrue);
    _git(repo, ['config', '--local', '--unset', 'hook.evilLocked.command']);
    expect(
      Process.runSync('git', [
        'show-ref',
        '--verify',
        '--quiet',
        'refs/heads/maprisma/dddd4444',
      ], workingDirectory: repo).exitCode,
      0,
    );
    _git(repo, ['worktree', 'unlock', wtLockedSync['path'] as String]);
    await git.removeWorktree(
      repo,
      wtLockedSync['path'] as String,
      'maprisma/dddd4444',
      env,
      strict: true,
    );

    // Manually deleted worktree dir is cleaned up cleanly by removeWorktreeBestEffortSync too.
    final wtGoneSync = await git.createWorktree(
      repo,
      '${Directory(repo).parent.path}/wt-gone-sync',
      'maprisma/dddd5555',
      env,
    );
    Directory(wtGoneSync['path'] as String).deleteSync(recursive: true);
    git.removeWorktreeBestEffortSync(
      repo,
      wtGoneSync['path'] as String,
      'maprisma/dddd5555',
      env,
    );
    expect(
      Process.runSync('git', [
        'show-ref',
        '--verify',
        '--quiet',
        'refs/heads/maprisma/dddd5555',
      ], workingDirectory: repo).exitCode,
      1,
    );
    await git.removeWorktree(
      repo,
      wtLockedSync['path'] as String,
      'maprisma/dddd4444',
      env,
      strict: true,
    );

    // Dangling/unregistered .git pointer is left intact by best-effort cleanup, while real reciprocal linked worktree
    // is safely removed when source repo fails filter checks (without running unsafe hook commands).
    final danglingDir = '${Directory(repo).parent.path}/wt-dangling';
    Directory(danglingDir).createSync();
    File(
      '$danglingDir/.git',
    ).writeAsStringSync('gitdir: $repo/.git/worktrees/nonexistent-entry\n');
    _git(repo, ['config', '--local', 'hook.evil.command', 'echo pwned']);
    await git.removeWorktree(
      repo,
      strayDir,
      'maprisma/99991112',
      env,
      strict: false,
    );
    expect(Directory(strayDir).existsSync(), isTrue);
    git.removeWorktreeBestEffortSync(
      repo,
      danglingDir,
      'maprisma/cccc3333',
      env,
    );
    expect(Directory(danglingDir).existsSync(), isTrue);
    _git(repo, ['config', '--local', '--unset', 'hook.evil.command']);

    final realWtForSync = '${Directory(repo).parent.path}/wt-real-sync';
    await git.createWorktree(repo, realWtForSync, 'maprisma/cccc3333', env);
    expect(Directory(realWtForSync).existsSync(), isTrue);
    _git(repo, ['config', '--local', 'hook.evil.command', 'echo pwned']);
    git.removeWorktreeBestEffortSync(
      repo,
      realWtForSync,
      'maprisma/cccc3333',
      env,
    );
    expect(Directory(realWtForSync).existsSync(), isFalse);
    _git(repo, ['config', '--local', '--unset', 'hook.evil.command']);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
