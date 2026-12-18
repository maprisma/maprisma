import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../protocol.dart';

typedef _GitRawResult = ({
  int exitCode,
  List<int> stdout,
  String stderr,
  bool truncated,
});

/// Safe, shell-free Git inspection and human-approved repository actions for
/// the AI Project Center.
class ProjectGit {
  const ProjectGit();

  static const int maxDiffBytes = 128 * 1024;
  static final _shaRe = RegExp(r'^[0-9a-f]{7,40}$');
  static final _worktreeBranchRe = RegExp(r'^maprisma/[0-9a-f]{8,16}$');

  static const _baseEnvKeys = {
    'PATH',
    'HOME',
    'USER',
    'LOGNAME',
    'LANG',
    'TMPDIR',
    'TEMP',
    'TMP',
    'TZ',
    'USERPROFILE',
    'SYSTEMROOT',
    'WINDIR',
    'COMSPEC',
    'APPDATA',
    'LOCALAPPDATA',
    'HOMEDRIVE',
    'HOMEPATH',
    'PATHEXT',
    'PROGRAMFILES',
    'PROGRAMFILES(X86)',
  };

  static const _pushEnvKeys = {
    ..._baseEnvKeys,
    'SSH_AUTH_SOCK',
    'GIT_ASKPASS',
    'GH_TOKEN',
    'GITHUB_TOKEN',
    'SSL_CERT_FILE',
    'SSL_CERT_DIR',
    'HTTP_PROXY',
    'HTTPS_PROXY',
    'NO_PROXY',
    'http_proxy',
    'https_proxy',
    'no_proxy',
  };

  static final _unsafeConfigRe = RegExp(
    r'^(filter\..*\.(smudge|clean|process)|diff\..*\.(command|textconv)|merge\..*\.driver|core\.(gitProxy|sshCommand|askPass))$',
    caseSensitive: false,
  );

  static Map<String, String> _env(
    Map<String, String> source, {
    bool push = false,
  }) {
    final allowed = push ? _pushEnvKeys : _baseEnvKeys;
    final allowedUpper = {for (final k in allowed) k.toUpperCase()};
    final win = Platform.isWindows;
    return {
      for (final entry in source.entries)
        if ((win
                ? allowedUpper.contains(entry.key.toUpperCase())
                : allowed.contains(entry.key)) ||
            entry.key.toUpperCase().startsWith('LC_') ||
            (push && entry.key.toUpperCase().startsWith('XDG_')))
          entry.key: entry.value,
      'GIT_TERMINAL_PROMPT': '0',
    };
  }

  /// Exposed for cross-platform environment tests.
  static Map<String, String> sanitizeEnvForTest(
    Map<String, String> source, {
    bool push = false,
  }) => _env(source, push: push);

  static String _cleanReason(String raw) {
    final clean = raw
        .replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return 'git command failed';
    return clean.length > 300 ? '${clean.substring(0, 299)}…' : clean;
  }

  static String _utf8Head(List<int> bytes, int limit) {
    if (bytes.length <= limit) {
      return utf8.decode(bytes, allowMalformed: true);
    }
    var end = limit;
    while (end > 0 && (bytes[end] & 0xc0) == 0x80) {
      end--;
    }
    return utf8.decode(bytes.sublist(0, end), allowMalformed: true);
  }

  static List<String> _gitArgs(List<String> args) => [
    '--no-pager',
    '-c',
    'core.fsmonitor=false',
    '-c',
    'core.quotepath=false',
    '-c',
    Platform.isWindows ? 'core.hooksPath=NUL' : 'core.hooksPath=/dev/null',
    '-c',
    'submodule.recurse=false',
    '-c',
    'diff.external=',
    ...args,
  ];

  static String _boundBranch(String branch) =>
      _utf8Head(utf8.encode(branch), 240);

  static String? _canonicalDir(String path) {
    try {
      return Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return null;
    }
  }

  Future<_GitRawResult> _runRaw(
    String cwd,
    List<String> args,
    Map<String, String> env, {
    Duration timeout = const Duration(seconds: 15),
    int maxBytes = 256 * 1024,
  }) async {
    final Process process;
    try {
      process = await Process.start(
        'git',
        _gitArgs(args),
        workingDirectory: cwd,
        environment: env,
        includeParentEnvironment: false,
        runInShell: false,
      );
    } on ProcessException {
      throw ServiceError('project_git_unavailable');
    }
    unawaited(process.stdin.close().catchError((Object _) {}));

    final outBytes = <int>[];
    final errBytes = <int>[];
    var truncated = false;
    var timedOut = false;

    void append(List<int> target, List<int> chunk, int cap) {
      if (target.length >= cap) {
        truncated = true;
        return;
      }
      final room = cap - target.length;
      if (chunk.length > room) {
        target.addAll(chunk.take(room));
        truncated = true;
        process.kill();
      } else {
        target.addAll(chunk);
      }
    }

    final outDone = Completer<void>();
    final errDone = Completer<void>();
    final outSub = process.stdout.listen(
      (chunk) => append(outBytes, chunk, maxBytes),
      onDone: () {
        if (!outDone.isCompleted) outDone.complete();
      },
      onError: (Object _) {
        if (!outDone.isCompleted) outDone.complete();
      },
    );
    final errSub = process.stderr.listen(
      (chunk) => append(errBytes, chunk, 32 * 1024),
      onDone: () {
        if (!errDone.isCompleted) errDone.complete();
      },
      onError: (Object _) {
        if (!errDone.isCompleted) errDone.complete();
      },
    );

    final timer = Timer(timeout, () {
      timedOut = true;
      process.kill();
    });
    final int code;
    try {
      code = await process.exitCode;
    } finally {
      timer.cancel();
      await Future.wait([
        outDone.future.timeout(const Duration(seconds: 2), onTimeout: () {}),
        errDone.future.timeout(const Duration(seconds: 2), onTimeout: () {}),
      ]);
      await outSub.cancel();
      await errSub.cancel();
    }
    if (timedOut) {
      throw ServiceError('project_git_failed', 'git timed out');
    }
    return (
      exitCode: code,
      stdout: outBytes,
      stderr: _utf8Head(errBytes, 32 * 1024),
      truncated: truncated,
    );
  }

  Future<({int exitCode, String stdout, String stderr, bool truncated})> _run(
    String cwd,
    List<String> args,
    Map<String, String> env, {
    Duration timeout = const Duration(seconds: 15),
    int maxBytes = 256 * 1024,
  }) async {
    final res = await _runRaw(cwd, args, env, timeout: timeout, maxBytes: maxBytes);
    return (
      exitCode: res.exitCode,
      stdout: _utf8Head(res.stdout, maxBytes),
      stderr: res.stderr,
      truncated: res.truncated,
    );
  }

  Future<bool> _insideWorkTree(String repoPath, Map<String, String> env) async {
    try {
      final res = await _run(repoPath, [
        'rev-parse',
        '--is-inside-work-tree',
      ], env);
      return res.exitCode == 0 && res.stdout.trim() == 'true';
    } on ServiceError {
      return false;
    }
  }

  Future<String> _branch(String repoPath, Map<String, String> env) async {
    final sym = await _run(repoPath, ['symbolic-ref', '--short', 'HEAD'], env);
    if (sym.exitCode == 0 && sym.stdout.trim().isNotEmpty) {
      return sym.stdout.trim();
    }
    return 'HEAD';
  }

  Future<String?> _head(String repoPath, Map<String, String> env) async {
    final res = await _run(repoPath, ['rev-parse', '--verify', 'HEAD'], env);
    if (res.exitCode != 0) return null;
    final sha = res.stdout.trim();
    return _shaRe.hasMatch(sha) ? sha : null;
  }

  Future<bool> _commitExists(
    String repoPath,
    String sha,
    Map<String, String> env,
  ) async {
    if (!_shaRe.hasMatch(sha)) return false;
    final res = await _run(repoPath, ['cat-file', '-e', '$sha^{commit}'], env);
    return res.exitCode == 0;
  }

  static bool _repoUsesLfsAttributes(String repoPath, Map<String, String> env) {
    final dotGit = p.join(repoPath, '.git');
    final dotGitIsDir =
        FileSystemEntity.typeSync(dotGit, followLinks: false) ==
        FileSystemEntityType.directory;
    final candidates = <String>{
      p.join(repoPath, '.gitattributes'),
      if (dotGitIsDir) p.join(dotGit, 'info', 'attributes'),
    };
    try {
      final listRes = Process.runSync(
        'git',
        _gitArgs([
          'ls-files',
          '-z',
          '--cached',
          '--others',
          '--exclude-standard',
          '--',
          '.gitattributes',
          '**/.gitattributes',
        ]),
        workingDirectory: repoPath,
        environment: env,
        includeParentEnvironment: false,
        runInShell: false,
      );
      if (listRes.exitCode != 0) return true;
      for (final rel in '${listRes.stdout}'.split('\u0000')) {
        if (rel.isEmpty) continue;
        final joined = p.normalize(p.join(repoPath, rel));
        if (p.isWithin(p.normalize(repoPath), joined)) {
          candidates.add(joined);
        }
      }
    } on ProcessException {
      return true;
    }
    for (final candidate in candidates) {
      try {
        final f = File(candidate);
        if (FileSystemEntity.typeSync(candidate, followLinks: false) ==
                FileSystemEntityType.file &&
            f.lengthSync() <= 512 * 1024 &&
            f.readAsStringSync().contains('filter=lfs')) {
          return true;
        }
      } on FileSystemException {
        return true;
      }
    }
    return false;
  }

  static bool _hasUnsafeFilterConfig(
    String nullScopedConfigStdout, {
    required String repoPath,
    required Map<String, String> env,
  }) {
    final parts = nullScopedConfigStdout.split('\u0000');
    var sawGlobalLfs = false;
    for (var i = 0; i + 1 < parts.length; i += 2) {
      final scope = parts[i];
      final entry = parts[i + 1];
      if (entry.isEmpty) continue;
      final nl = entry.indexOf('\n');
      final key = (nl >= 0 ? entry.substring(0, nl) : entry).toLowerCase();
      final val = nl >= 0 ? entry.substring(nl + 1) : '';
      if (val.trim().isEmpty) continue;
      if (!_unsafeConfigRe.hasMatch(key)) continue;
      if ((scope == 'global' || scope == 'system') &&
          key.startsWith('filter.lfs.')) {
        sawGlobalLfs = true;
        continue;
      }
      return true;
    }
    if (sawGlobalLfs && _repoUsesLfsAttributes(repoPath, env)) return true;
    return false;
  }

  Future<void> _checkSafeFilters(
    String repoPath,
    Map<String, String> env,
  ) async {
    final res = await _run(repoPath, [
      'config',
      '--list',
      '--null',
      '--show-scope',
    ], env);
    if (res.exitCode != 0 || res.truncated) {
      throw ServiceError('project_git_failed', _cleanReason(res.stderr));
    }
    if (_hasUnsafeFilterConfig(res.stdout, repoPath: repoPath, env: env)) {
      throw ServiceError(
        'project_git_unsafe_filters',
        'Repository Git filters or external diff/transport commands cannot run automatically.',
      );
    }
  }

  Future<String> _ensureRepoRoot(
    String repoPath,
    Map<String, String> env,
  ) async {
    final topRes = await _run(repoPath, ['rev-parse', '--show-toplevel'], env);
    final topReal = topRes.exitCode == 0
        ? _canonicalDir(topRes.stdout.trim())
        : null;
    final repoReal = _canonicalDir(repoPath);
    if (topReal == null || repoReal == null || topReal != repoReal) {
      throw ServiceError('project_git_unavailable');
    }
    await _checkSafeFilters(topReal, env);
    return topReal;
  }

  static List<Map<String, String>> _parsePorcelain(
    String raw, {
    int limit = 500,
  }) {
    final files = <Map<String, String>>[];
    for (final line in const LineSplitter().convert(raw)) {
      if (line.length < 4) continue;
      final status = line.substring(0, 2);
      var path = line.substring(3);
      if (path.contains(' -> ')) {
        path = path.split(' -> ').last;
      }
      if (path.isEmpty) continue;
      files.add({'status': status.trim().isEmpty ? '?' : status, 'path': path});
      if (files.length >= limit) break;
    }
    return files;
  }

  /// Fast synchronous check whether [repoPath] or an ancestor contains `.git`.
  static bool hasGitRepo(String repoPath) {
    var current = p.normalize(p.absolute(repoPath));
    while (true) {
      try {
        if (FileSystemEntity.typeSync(
              p.join(current, '.git'),
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
          return true;
        }
      } on FileSystemException {
        return false;
      }
      final parent = p.dirname(current);
      if (parent == current) return false;
      current = parent;
    }
  }

  /// Captures base revision and dirty status synchronously before a run starts,
  /// returning `{'is_git_repo': false}` immediately without subprocesses when no
  /// `.git` entry exists.
  Map<String, dynamic> snapshotSync(
    String repoPath, {
    Map<String, String>? environment,
  }) {
    if (!hasGitRepo(repoPath)) return const {'is_git_repo': false};
    final env = _env(environment ?? Platform.environment);
    ProcessResult runSync(List<String> args) => Process.runSync(
      'git',
      _gitArgs(args),
      workingDirectory: repoPath,
      environment: env,
      includeParentEnvironment: false,
      runInShell: false,
    );

    try {
      final inside = runSync(['rev-parse', '--is-inside-work-tree']);
      if (inside.exitCode != 0 || '${inside.stdout}'.trim() != 'true') {
        return const {'is_git_repo': false};
      }
      final topRes = runSync(['rev-parse', '--show-toplevel']);
      final worktreeRoot = topRes.exitCode == 0
          ? _canonicalDir('${topRes.stdout}'.trim())
          : null;
      final projectReal = _canonicalDir(repoPath);
      final filterRes = runSync(['config', '--list', '--null', '--show-scope']);
      if (filterRes.exitCode != 0 ||
          _hasUnsafeFilterConfig(
            '${filterRes.stdout}',
            repoPath: repoPath,
            env: env,
          )) {
        return const {'is_git_repo': false};
      }
      final sym = runSync(['symbolic-ref', '--short', 'HEAD']);
      final branchRaw = sym.exitCode == 0 && '${sym.stdout}'.trim().isNotEmpty
          ? '${sym.stdout}'.trim()
          : 'HEAD';
      final branch = _boundBranch(branchRaw);
      final headRes = runSync(['rev-parse', '--verify', 'HEAD']);
      final headRaw = headRes.exitCode == 0 ? '${headRes.stdout}'.trim() : '';
      final baseCommit = _shaRe.hasMatch(headRaw) ? headRaw : null;
      final statusRes = runSync([
        'status',
        '--porcelain=v1',
        '--untracked-files=normal',
        '--',
        '.',
      ]);
      final dirty =
          statusRes.exitCode == 0 && '${statusRes.stdout}'.trim().isNotEmpty;
      return {
        'is_git_repo': true,
        'base_commit': ?baseCommit,
        'git_branch': branch,
        'base_dirty': dirty,
        if (worktreeRoot != null && worktreeRoot.length <= 1024)
          'worktree_root': worktreeRoot,
        if (projectReal != null && projectReal.length <= 1024)
          'project_path': projectReal,
      };
    } on ProcessException {
      return const {'is_git_repo': false};
    }
  }

  /// Captures base revision and dirty status before a run starts.
  Future<Map<String, dynamic>> snapshot(
    String repoPath, {
    Map<String, String>? environment,
  }) async => snapshotSync(repoPath, environment: environment);

  /// Returns changed files, commits since [snapshot] base, and bounded unified diff.
  Future<Map<String, dynamic>> diff(
    String repoPath,
    Map<String, dynamic>? snapshot, {
    Map<String, String>? environment,
  }) async {
    final env = _env(environment ?? Platform.environment);
    if (!await _insideWorkTree(repoPath, env)) {
      return const {
        'is_git_repo': false,
        'files': <Map<String, String>>[],
        'commits_since_base': <Map<String, String>>[],
        'diff': '',
        'truncated': false,
        'status_truncated': false,
        'status_failed': false,
      };
    }
    await _checkSafeFilters(repoPath, env);
    final branch = await _branch(repoPath, env);
    final head = await _head(repoPath, env);
    final statusRes = await _run(repoPath, [
      'status',
      '--porcelain=v1',
      '-uall',
      '--',
      '.',
    ], env);
    final files = statusRes.exitCode == 0
        ? _parsePorcelain(statusRes.stdout, limit: 500)
        : const <Map<String, String>>[];

    final rawBase = snapshot?['base_commit'];
    final hasValidBase =
        rawBase is String && await _commitExists(repoPath, rawBase, env);
    final baseCommit = hasValidBase ? rawBase : null;

    final diffArgs = [
      'diff',
      '--no-ext-diff',
      '--no-textconv',
      '--no-color',
      if (baseCommit != null)
        baseCommit
      else if (head != null)
        'HEAD'
      else
        '--cached',
      '--',
    ];
    final diffRes = await _run(repoPath, diffArgs, env, maxBytes: maxDiffBytes);

    final commits = <Map<String, String>>[];
    if (baseCommit != null) {
      final logRes = await _run(repoPath, [
        'log',
        '--format=%H%x09%s',
        '-n',
        '20',
        '$baseCommit..HEAD',
      ], env);
      if (logRes.exitCode == 0) {
        for (final line in const LineSplitter().convert(logRes.stdout)) {
          final tab = line.indexOf('\t');
          if (tab <= 0) continue;
          commits.add({
            'sha': line.substring(0, tab),
            'subject': line.substring(tab + 1),
          });
        }
      }
    }

    final remoteRes = await _run(repoPath, ['remote'], env);
    final hasRemote =
        remoteRes.exitCode == 0 && remoteRes.stdout.trim().isNotEmpty;
    var ahead = 0;
    if (head != null) {
      final aheadRes = await _run(repoPath, [
        'rev-list',
        '--count',
        '@{u}..HEAD',
      ], env);
      if (aheadRes.exitCode == 0) {
        ahead = int.tryParse(aheadRes.stdout.trim()) ?? 0;
      }
    }

    return {
      'is_git_repo': true,
      'branch': branch,
      'base_commit': ?baseCommit,
      'head_commit': ?head,
      'base_dirty': snapshot?['base_dirty'] == true,
      'files': files,
      'commits_since_base': commits,
      'has_remote': hasRemote,
      'ahead': ahead,
      'diff': diffRes.stdout,
      'truncated': diffRes.truncated || statusRes.truncated,
      'status_truncated': statusRes.truncated,
      'status_failed': statusRes.exitCode != 0,
    };
  }

  /// Stages working-tree changes and creates a git commit with [message].
  Future<Map<String, dynamic>> commit(
    String repoPath,
    String message,
    Map<String, String> rawEnv,
  ) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('\x00') ||
        utf8.encode(trimmed).length > 2000) {
      throw const FormatException('Invalid commit message');
    }
    final env = _env(rawEnv);
    if (!await _insideWorkTree(repoPath, env)) {
      throw ServiceError('project_git_unavailable');
    }
    await _ensureRepoRoot(repoPath, env);
    final addRes = await _run(repoPath, ['add', '-A', '--', '.'], env);
    if (addRes.exitCode != 0) {
      throw ServiceError('project_git_failed', _cleanReason(addRes.stderr));
    }
    final cachedRes = await _run(repoPath, [
      'diff',
      '--cached',
      '--quiet',
    ], env);
    if (cachedRes.exitCode == 0) {
      throw ServiceError('project_git_nothing_to_commit');
    }
    final commitRes = await _run(
      repoPath,
      ['commit', '-m', trimmed],
      env,
      timeout: const Duration(seconds: 30),
    );
    if (commitRes.exitCode != 0) {
      throw ServiceError(
        'project_git_failed',
        _cleanReason(
          commitRes.stderr.isNotEmpty ? commitRes.stderr : commitRes.stdout,
        ),
      );
    }
    final newHead = await _head(repoPath, env);
    return {
      'commit': ?newHead,
      'output': _cleanReason(
        commitRes.stdout.isNotEmpty ? commitRes.stdout : commitRes.stderr,
      ),
    };
  }

  /// Pushes commits using host git/SSH credentials (human-approved action).
  Future<Map<String, dynamic>> push(
    String repoPath,
    Map<String, String> rawEnv,
  ) async {
    final env = _env(rawEnv, push: true);
    if (!await _insideWorkTree(repoPath, env)) {
      throw ServiceError('project_git_unavailable');
    }
    final res = await _run(
      repoPath,
      ['push'],
      env,
      timeout: const Duration(seconds: 60),
    );
    if (res.exitCode != 0) {
      throw ServiceError(
        'project_git_failed',
        _cleanReason(res.stderr.isNotEmpty ? res.stderr : res.stdout),
      );
    }
    return {
      'output': _cleanReason(res.stderr.isNotEmpty ? res.stderr : res.stdout),
    };
  }

  /// Discards agent changes back to the recorded clean [snapshot] base commit.
  Future<void> discard(
    String repoPath,
    Map<String, dynamic>? snapshot,
    Map<String, String> rawEnv,
  ) async {
    final env = _env(rawEnv);
    if (snapshot == null ||
        snapshot['is_git_repo'] != true ||
        !await _insideWorkTree(repoPath, env)) {
      throw ServiceError('project_git_unavailable');
    }
    final baseCommit = snapshot['base_commit'];
    if (snapshot['base_dirty'] == true ||
        baseCommit is! String ||
        !await _commitExists(repoPath, baseCommit, env)) {
      throw ServiceError('project_git_dirty_base');
    }
    final topReal = await _ensureRepoRoot(repoPath, env);
    final snapWorktree = snapshot['worktree_root'];
    final snapProject = snapshot['project_path'];
    if ((snapWorktree is String && snapWorktree != topReal) ||
        (snapProject is String && snapProject != _canonicalDir(repoPath))) {
      throw ServiceError('project_git_unavailable');
    }
    final expectedBranch = snapshot['git_branch'];
    if (expectedBranch is String &&
        expectedBranch != _boundBranch(await _branch(repoPath, env))) {
      throw ServiceError('project_git_branch_changed');
    }
    final currentHead = await _head(repoPath, env);
    if (currentHead == null || currentHead != baseCommit) {
      throw ServiceError(
        'project_git_discard_head_moved',
        'HEAD changed after the run started; review commits and reset manually if intended.',
      );
    }
    final resetRes = await _run(
      repoPath,
      ['reset', '--hard', 'HEAD'],
      env,
      timeout: const Duration(seconds: 30),
    );
    if (resetRes.exitCode != 0) {
      throw ServiceError('project_git_failed', _cleanReason(resetRes.stderr));
    }
    final cleanRes = await _run(
      repoPath,
      ['clean', '-fd'],
      env,
      timeout: const Duration(seconds: 30),
    );
    if (cleanRes.exitCode != 0) {
      throw ServiceError('project_git_failed', _cleanReason(cleanRes.stderr));
    }
  }

  /// Creates an isolated Git worktree and branch for one project run.
  Future<Map<String, dynamic>> createWorktree(
    String repoPath,
    String worktreePath,
    String branchName,
    Map<String, String> rawEnv,
  ) async {
    if (!_worktreeBranchRe.hasMatch(branchName)) {
      throw const FormatException('Invalid worktree branch');
    }
    final env = _env(rawEnv);
    if (!await _insideWorkTree(repoPath, env)) {
      throw ServiceError('project_git_unavailable');
    }
    final repoRoot = await _ensureRepoRoot(repoPath, env);
    final baseCommit = await _head(repoPath, env);
    if (baseCommit == null) {
      throw ServiceError('project_git_unavailable');
    }
    final statusRes = await _run(repoPath, [
      'status',
      '--porcelain=v1',
      '--untracked-files=normal',
      '--',
      '.',
    ], env);
    if (statusRes.exitCode != 0 || statusRes.stdout.trim().isNotEmpty) {
      throw ServiceError('project_git_dirty_base');
    }
    final baseBranch = _boundBranch(await _branch(repoPath, env));
    await removeWorktree(repoPath, worktreePath, branchName, rawEnv);
    final addRes = await _run(
      repoPath,
      ['worktree', 'add', '-b', branchName, worktreePath, 'HEAD'],
      env,
      timeout: const Duration(seconds: 30),
    );
    if (addRes.exitCode != 0) {
      throw ServiceError(
        'project_git_failed',
        _cleanReason(addRes.stderr.isNotEmpty ? addRes.stderr : addRes.stdout),
      );
    }
    return {
      'path': _canonicalDir(worktreePath) ?? worktreePath,
      'branch': branchName,
      'base_commit': baseCommit,
      'base_branch': baseBranch,
      'repo_root': repoRoot,
    };
  }

  Future<bool> _isRegisteredWorktree(
    String repoPath,
    String worktreePath,
    Map<String, String> env, {
    String? expectedBranch,
  }) async {
    final wtCanon = _canonicalDir(worktreePath);
    if (wtCanon == null) return false;
    final wtCmp = Platform.isWindows ? wtCanon.toLowerCase() : wtCanon;
    final listRes = await _run(repoPath, [
      'worktree',
      'list',
      '--porcelain',
      '-z',
    ], env);
    if (listRes.exitCode != 0 || listRes.truncated) return false;
    String? curPath;
    String? curBranch;
    var foundMatch = false;
    void flush() {
      if (curPath == null) return;
      final regCanon = _canonicalDir(curPath!);
      final regCmp = regCanon != null
          ? (Platform.isWindows ? regCanon.toLowerCase() : regCanon)
          : null;
      if (regCmp == wtCmp) {
        if (expectedBranch == null || curBranch == 'refs/heads/$expectedBranch') {
          foundMatch = true;
        }
      }
      curPath = null;
      curBranch = null;
    }
    for (final token in listRes.stdout.split('\u0000')) {
      if (token.isEmpty) {
        flush();
      } else if (token.startsWith('worktree ')) {
        curPath = token.substring('worktree '.length);
      } else if (token.startsWith('branch ')) {
        curBranch = token.substring('branch '.length);
      }
    }
    flush();
    return foundMatch;
  }

  Future<void> _verifyWorktreeRegistration(
    String repoPath,
    String worktreePath,
    String branchName,
    Map<String, String> env,
  ) async {
    final mainCommonRes = await _run(repoPath, ['rev-parse', '--git-common-dir'], env);
    final wtCommonRes = await _run(worktreePath, ['rev-parse', '--git-common-dir'], env);
    if (mainCommonRes.exitCode != 0 || wtCommonRes.exitCode != 0) {
      throw ServiceError('project_git_unavailable');
    }
    final mainCommon = _canonicalDir(
      p.isAbsolute(mainCommonRes.stdout.trim())
          ? mainCommonRes.stdout.trim()
          : p.join(repoPath, mainCommonRes.stdout.trim()),
    );
    final wtCommon = _canonicalDir(
      p.isAbsolute(wtCommonRes.stdout.trim())
          ? wtCommonRes.stdout.trim()
          : p.join(worktreePath, wtCommonRes.stdout.trim()),
    );
    final mainCmp = Platform.isWindows ? mainCommon?.toLowerCase() : mainCommon;
    final wtCmp = Platform.isWindows ? wtCommon?.toLowerCase() : wtCommon;
    if (mainCmp == null || wtCmp == null || mainCmp != wtCmp) {
      throw ServiceError('project_git_unavailable');
    }
    if (!await _isRegisteredWorktree(repoPath, worktreePath, env)) {
      throw ServiceError('project_git_unavailable');
    }
  }

  /// Removes a project run's temporary worktree directory and branch.
  Future<void> removeWorktree(
    String repoPath,
    String worktreePath,
    String? branchName,
    Map<String, String> rawEnv,
  ) async {
    final env = _env(rawEnv);
    final registered = await _isRegisteredWorktree(repoPath, worktreePath, env);
    var removedByGit = false;
    try {
      final rem = await _run(
        repoPath,
        ['worktree', 'remove', '--force', worktreePath],
        env,
        timeout: const Duration(seconds: 15),
      );
      removedByGit = rem.exitCode == 0;
    } on ServiceError {
      // Best-effort removal when repo or worktree is already gone.
    }
    try {
      await _run(
        repoPath,
        ['worktree', 'prune'],
        env,
        timeout: const Duration(seconds: 10),
      );
    } on ServiceError {
      // Best-effort prune.
    }
    if (removedByGit || registered) {
      try {
        final dir = Directory(worktreePath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Best-effort local cleanup.
      }
    }
    if (branchName != null && _worktreeBranchRe.hasMatch(branchName)) {
      try {
        await _run(
          repoPath,
          ['branch', '-D', branchName],
          env,
          timeout: const Duration(seconds: 10),
        );
      } on ServiceError {
        // Branch may already be absent.
      }
    }
  }

  /// Synchronously cleans up a temporary worktree on project delete or move.
  void removeWorktreeBestEffortSync(
    String repoPath,
    String worktreePath,
    String? branchName,
    Map<String, String> rawEnv,
  ) {
    final env = _env(rawEnv);
    void runQuiet(List<String> args) {
      try {
        Process.runSync(
          'git',
          _gitArgs(args),
          workingDirectory: repoPath,
          environment: env,
          includeParentEnvironment: false,
          runInShell: false,
        );
      } on ProcessException {
        // Best-effort cleanup.
      }
    }

    runQuiet(['worktree', 'remove', '--force', worktreePath]);
    runQuiet(['worktree', 'prune']);
    try {
      final dir = Directory(worktreePath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort local cleanup.
    }
    if (branchName != null && _worktreeBranchRe.hasMatch(branchName)) {
      runQuiet(['branch', '-D', branchName]);
    }
  }

  /// Commits any uncommitted worktree changes, merges [branchName] into the
  /// clean primary checkout at [repoPath], and removes the temporary worktree.
  Future<Map<String, dynamic>> mergeWorktree(
    String repoPath,
    String worktreePath,
    String branchName,
    Map<String, String> rawEnv, {
    String? expectedBaseBranch,
    String? commitMessage,
  }) async {
    if (!_worktreeBranchRe.hasMatch(branchName)) {
      throw const FormatException('Invalid worktree branch');
    }
    final env = _env(rawEnv);
    if (!await _insideWorkTree(repoPath, env) ||
        !Directory(worktreePath).existsSync()) {
      throw ServiceError('project_git_unavailable');
    }
    await _ensureRepoRoot(repoPath, env);
    await _ensureRepoRoot(worktreePath, env);
    await _verifyWorktreeRegistration(repoPath, worktreePath, branchName, env);
    if (expectedBaseBranch != null &&
        expectedBaseBranch.isNotEmpty &&
        _boundBranch(await _branch(repoPath, env)) != expectedBaseBranch) {
      throw ServiceError('project_git_branch_changed');
    }
    if (await _branch(worktreePath, env) != branchName) {
      throw ServiceError('project_git_branch_changed');
    }
    final baseStatus = await _run(repoPath, [
      'status',
      '--porcelain=v1',
      '--untracked-files=normal',
      '--',
      '.',
    ], env);
    if (baseStatus.exitCode != 0 ||
        baseStatus.truncated ||
        baseStatus.stdout.trim().isNotEmpty) {
      if (baseStatus.exitCode != 0 || baseStatus.truncated) {
        throw ServiceError('project_git_failed', 'Base repository status check failed.');
      }
      throw ServiceError('project_git_dirty_base');
    }
    final wtStatus = await _run(worktreePath, [
      'status',
      '--porcelain=v1',
      '-uall',
      '--',
      '.',
    ], env);
    if (wtStatus.exitCode != 0 || wtStatus.truncated) {
      throw ServiceError(
        'project_git_failed',
        'Worktree status output was truncated or failed; aborting merge.',
      );
    }
    if (wtStatus.stdout.trim().isNotEmpty) {
      final trimmed = commitMessage?.trim() ?? '';
      await commit(
        worktreePath,
        trimmed.isNotEmpty ? trimmed : 'Apply Maprisma project changes',
        rawEnv,
      );
    }
    final aheadRes = await _run(repoPath, [
      'rev-list',
      '--count',
      'HEAD..$branchName',
    ], env);
    final ahead = aheadRes.exitCode == 0
        ? int.tryParse(aheadRes.stdout.trim()) ?? 0
        : 0;
    if (ahead <= 0) {
      throw ServiceError('project_git_nothing_to_commit');
    }
    final (xFlags, mergeFlags, clearCfg) = await _mergeStrategyOptions(
      repoPath,
      env,
    );
    await _checkUntrackedMergeCollisions(
      repoPath,
      branchName,
      env,
      xFlags: xFlags,
      clearCfg: clearCfg,
    );
    final mergeRes = await _run(
      repoPath,
      [
        ...clearCfg,
        'merge',
        '--no-edit',
        '--no-overwrite-ignore',
        '--strategy=ort',
        ...mergeFlags,
        ...xFlags,
        branchName,
      ],
      env,
      timeout: const Duration(seconds: 30),
    );
    if (mergeRes.exitCode != 0) {
      try {
        await _run(repoPath, ['merge', '--abort'], env);
      } on ServiceError {
        // Best-effort abort.
      }
      throw ServiceError(
        'project_git_merge_conflict',
        _cleanReason(
          mergeRes.stderr.isNotEmpty ? mergeRes.stderr : mergeRes.stdout,
        ),
      );
    }
    await removeWorktree(repoPath, worktreePath, branchName, rawEnv);
    final newHead = await _head(repoPath, env);
    return {'commit': ?newHead, 'merged': true};
  }

  static const _safeOrtXOpts = {
    'ours',
    'theirs',
    'patience',
    'ignore-space-change',
    'ignore-all-space',
    'ignore-space-at-eol',
    'ignore-cr-at-eol',
    'renormalize',
    'no-renormalize',
  };
  static const _safeMergeFlags = {'--ff', '--no-ff', '--ff-only'};

  Future<String?> _fullBranchName(
    String repoPath,
    Map<String, String> env,
  ) async {
    final res = await _runRaw(repoPath, ['symbolic-ref', '-q', 'HEAD'], env);
    if (res.exitCode == 1 && !res.truncated) return null;
    if (res.exitCode != 0 || res.truncated) {
      throw ServiceError('project_git_failed', _cleanReason(res.stderr));
    }
    var raw = res.stdout;
    if (raw.isNotEmpty && raw.last == 10) {
      raw = raw.sublist(0, raw.length - 1);
    }
    final String ref;
    try {
      ref = utf8.decode(raw, allowMalformed: false);
    } on FormatException {
      throw ServiceError('project_git_failed', 'Unsupported branch name encoding');
    }
    const prefix = 'refs/heads/';
    return ref.startsWith(prefix) ? ref.substring(prefix.length) : null;
  }

  Future<(List<String>, List<String>, List<String>)> _mergeStrategyOptions(
    String repoPath,
    Map<String, String> env,
  ) async {
    final base = await _fullBranchName(repoPath, env);
    if (base == null || base.isEmpty) {
      return (const <String>[], const <String>[], const <String>[]);
    }
    final cfgKey = 'branch.$base.mergeOptions';
    final res = await _run(repoPath, ['config', '--get', '--null', cfgKey], env);
    if (res.exitCode == 1) {
      return (const <String>[], const <String>[], const <String>[]);
    }
    if (res.exitCode != 0 || res.truncated) {
      throw ServiceError('project_git_failed', _cleanReason(res.stderr));
    }
    final line = res.stdout.replaceAll('\u0000', '').trim();
    if (line.isEmpty) {
      return (const <String>[], const <String>[], ['-c', '$cfgKey=']);
    }
    final words = line.split(RegExp(r'\s+'));
    final xTokens = <String>[];
    final mTokens = <String>[];
    var i = 0;
    while (i < words.length) {
      final tok = words[i];
      if (_safeMergeFlags.contains(tok)) {
        mTokens.add(tok);
        i += 1;
        continue;
      }
      String opt;
      if (tok == '-X' && i + 1 < words.length) {
        opt = words[i + 1];
        i += 2;
      } else if (tok.startsWith('-X')) {
        opt = tok.substring(2);
        i += 1;
      } else {
        throw ServiceError(
          'project_git_failed',
          'Unsupported branch mergeOptions: $tok',
        );
      }
      if (!_safeOrtXOpts.contains(opt)) {
        throw ServiceError(
          'project_git_failed',
          'Unsupported merge strategy option: $opt',
        );
      }
      xTokens.add('-X$opt');
    }
    return (xTokens, mTokens, ['-c', '$cfgKey=']);
  }

  Future<void> _checkUntrackedMergeCollisions(
    String repoPath,
    String branchName,
    Map<String, String> env, {
    List<String> xFlags = const [],
    List<String> clearCfg = const [],
  }) async {
    final mtRes = await _runRaw(repoPath, [
      ...clearCfg,
      'merge-tree',
      '--write-tree',
      '--name-only',
      '-z',
      ...xFlags,
      'HEAD',
      branchName,
    ], env);
    if (mtRes.truncated || (mtRes.exitCode != 0 && mtRes.exitCode != 1)) {
      throw ServiceError('project_git_failed', _cleanReason(mtRes.stderr));
    }
    if (mtRes.exitCode == 1) {
      throw ServiceError(
        'project_git_merge_conflict',
        _cleanReason(mtRes.stderr.isNotEmpty ? mtRes.stderr : 'Merge conflict'),
      );
    }
    final mtRaw = latin1.decode(mtRes.stdout);
    final nulIdx = mtRaw.indexOf('\u0000');
    final mergeTree = (nulIdx >= 0 ? mtRaw.substring(0, nulIdx) : mtRaw).trim();
    if (!_shaRe.hasMatch(mergeTree)) {
      throw ServiceError('project_git_failed', 'Invalid merge-tree result');
    }

    final diffRes = await _runRaw(repoPath, [
      'diff-tree',
      '-r',
      '-z',
      '--no-commit-id',
      '--diff-filter=ACMRT',
      '--name-only',
      'HEAD',
      mergeTree,
    ], env);
    if (diffRes.exitCode != 0 || diffRes.truncated) {
      throw ServiceError('project_git_failed', _cleanReason(diffRes.stderr));
    }
    final incoming = [
      for (final raw in latin1.decode(diffRes.stdout).split('\u0000'))
        if (raw.isNotEmpty) raw,
    ];
    if (incoming.isEmpty) return;

    final querySpecs = <String>[];
    final seenSpecs = <String>{};
    for (final rel in incoming) {
      final parts = rel.split('/');
      if (rel.startsWith('/') ||
          parts.any((s) => s.isEmpty || s == '.' || s == '..')) {
        throw ServiceError(
          'project_git_merge_conflict',
          'Unsafe incoming merge path: $rel',
        );
      }
      if (seenSpecs.add(rel)) querySpecs.add(':(literal)$rel');
      var cur = repoPath;
      var ancRel = '';
      for (var i = 0; i < parts.length - 1; i++) {
        cur = p.join(cur, parts[i]);
        ancRel = ancRel.isEmpty ? parts[i] : '$ancRel/${parts[i]}';
        final type = FileSystemEntity.typeSync(cur, followLinks: false);
        if (type != FileSystemEntityType.notFound &&
            type != FileSystemEntityType.directory) {
          if (seenSpecs.add(ancRel)) querySpecs.add(':(literal)$ancRel');
        }
      }
    }

    const batchSize = 100;
    for (var start = 0; start < querySpecs.length; start += batchSize) {
      final end = start + batchSize < querySpecs.length
          ? start + batchSize
          : querySpecs.length;
      final batch = querySpecs.sublist(start, end);
      for (final baseArgs in const [
        ['ls-files', '-z', '--others', '--exclude-standard', '--'],
        [
          'ls-files',
          '-z',
          '--others',
          '--ignored',
          '--exclude-standard',
          '--',
        ],
      ]) {
        final obsRes = await _runRaw(repoPath, [...baseArgs, ...batch], env);
        if (obsRes.exitCode != 0) {
          throw ServiceError(
            'project_git_failed',
            _cleanReason(obsRes.stderr),
          );
        }
        if (obsRes.truncated) {
          throw ServiceError(
            'project_git_merge_conflict',
            'Merge would overwrite local ignored or untracked files',
          );
        }
        for (final entry in latin1.decode(obsRes.stdout).split('\u0000')) {
          if (entry.isNotEmpty) {
            throw ServiceError(
              'project_git_merge_conflict',
              'Merge would overwrite local ignored or untracked path: $entry',
            );
          }
        }
      }
    }
  }
}
