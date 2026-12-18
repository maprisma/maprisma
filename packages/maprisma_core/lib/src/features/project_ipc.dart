import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../action_rules.dart' show RuleRefused;
import '../posix_ffi.dart';
import '../prompt_input.dart' show writePrivateFileAt;
import '../protocol.dart';
import 'projects_mcp.dart' show projectsMcpMaxLine;

const _socketName = 'ipc-socket';
const _tokenName = 'ipc-token';
const _maxSocketPathBytes = 104;
const _maxResponseBytes = 4 * 1024 * 1024;
const _maxClients = 8;

/// Operations allowed over the private local Project Center IPC socket.
/// Human-acceptance and repository-mutating Git actions stay host-only.
const projectIpcOperations = {
  'profiles',
  'summary',
  'list',
  'get',
  'save',
  'move',
  'set_importance',
  'set_schedule',
  'delete',
  'review',
  'setup',
  'setup_apply',
  'plan',
  'run',
  'continue',
  'pause',
  'message',
  'message_drop',
  'rework',
  'git_diff',
  'logs',
};

typedef ProjectIpcDispatch =
    Future<Map<String, dynamic>> Function(
      String operation,
      Map<String, dynamic> params, {
      bool refresh,
    });

/// Thrown by [ProjectIpcClient] when no live authenticated owner socket exists.
final class ProjectIpcUnavailable implements Exception {
  const ProjectIpcUnavailable();
}

bool _constantTimeEquals(String a, String b) {
  final x = utf8.encode(a);
  final y = utf8.encode(b);
  if (x.length != y.length) return false;
  var diff = 0;
  for (var i = 0; i < x.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}

/// Private per-user Unix domain socket hosted by the single authoritative
/// [AiProjectCenterPlugin] store owner.
final class ProjectIpcServer {
  ProjectIpcServer._(
    this._server,
    this._dirFd,
    this._io,
    this._token,
    this._dispatch,
  ) {
    _sub = _server.listen(_accept);
  }

  final ServerSocket _server;
  final int _dirFd;
  final Posix _io;
  final String _token;
  final ProjectIpcDispatch _dispatch;
  late final StreamSubscription<Socket> _sub;
  final _clients = <Socket>{};
  var _closed = false;

  static String _randomToken() => List.generate(
    32,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  /// Starts the private IPC socket inside [directory] (already `flock`ed via
  /// [dirFd]). Returns `null` if non-Linux or socket path exceeds Unix limits.
  static Future<ProjectIpcServer?> start(
    String directory,
    int dirFd,
    Posix io,
    ProjectIpcDispatch dispatch,
  ) async {
    if (!Platform.isLinux) return null;
    final socketPath = p.join(directory, _socketName);
    if (utf8.encode(socketPath).length > _maxSocketPathBytes) return null;
    for (final name in const [_socketName, _tokenName]) {
      try {
        io.unlinkAt(dirFd, name);
      } on FileSystemException {
        // Not present.
      }
    }
    final token = _randomToken();
    writePrivateFileAt(io, dirFd, _tokenName, utf8.encode(token));
    final ServerSocket server;
    try {
      server = await ServerSocket.bind(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
      );
      io.chmodPath(socketPath, 0x180);
    } on Object {
      try {
        io.unlinkAt(dirFd, _socketName);
      } on FileSystemException {
        // Best-effort cleanup.
      }
      try {
        io.unlinkAt(dirFd, _tokenName);
      } on FileSystemException {
        // Best-effort cleanup.
      }
      return null;
    }
    return ProjectIpcServer._(server, dirFd, io, token, dispatch);
  }

  void _accept(Socket client) {
    if (_closed || _clients.length >= _maxClients) {
      client.destroy();
      return;
    }
    _clients.add(client);
    unawaited(_serve(client));
  }

  Future<void> _serve(Socket client) async {
    final buffer = <int>[];
    var done = false;
    final receiveTimer = Timer(const Duration(seconds: 10), client.destroy);
    Timer? dispatchTimer;
    try {
      await for (final chunk in client) {
        if (_closed || done) break;
        for (final byte in chunk) {
          if (byte == 10) {
            done = true;
            receiveTimer.cancel();
            dispatchTimer = Timer(const Duration(seconds: 35), client.destroy);
            await _handleFrame(client, buffer);
            break;
          }
          if (buffer.length >= projectsMcpMaxLine) {
            _writeError(client, 'request_too_large');
            done = true;
            break;
          }
          buffer.add(byte);
        }
        if (done) break;
      }
    } on Object {
      // Drop misbehaving or disconnected client quietly.
    } finally {
      receiveTimer.cancel();
      dispatchTimer?.cancel();
      _clients.remove(client);
      try {
        await client.close();
      } on Object {
        // Ignore close errors before destroying.
      }
      client.destroy();
    }
  }

  void _writeJson(Socket client, Map<String, Object?> payload) {
    try {
      client.writeln(jsonEncode(payload));
    } on Object {
      // Peer closed early.
    }
  }

  void _writeError(Socket client, String code, [String? message]) {
    _writeJson(client, {
      'error': {
        'code': code,
        if (message != null && message.isNotEmpty) 'message': message,
      },
    });
  }

  Future<void> _handleFrame(Socket client, List<int> bytes) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      _writeError(client, 'invalid_request');
      return;
    }
    if (decoded is! Map ||
        decoded['token'] is! String ||
        decoded['operation'] is! String ||
        decoded['params'] is! Map) {
      _writeError(client, 'invalid_request');
      return;
    }
    if (!_constantTimeEquals(decoded['token'] as String, _token)) {
      _writeError(client, 'unauthorized');
      return;
    }
    final op = decoded['operation'] as String;
    if (!projectIpcOperations.contains(op)) {
      _writeError(client, 'project_operation_unknown');
      return;
    }
    final rawParams = decoded['params'] as Map;
    if (rawParams.keys.any((k) => k is! String)) {
      _writeError(client, 'invalid_request');
      return;
    }
    final params = Map<String, dynamic>.from(rawParams);
    final refresh = decoded['refresh'] == true;
    try {
      final result = await _dispatch(op, params, refresh: refresh);
      _writeJson(client, {'result': result});
    } on FormatException catch (error) {
      _writeError(client, 'invalid_request', error.message);
    } on ServiceError catch (error) {
      _writeError(client, error.code, error.reason);
    } on RuleRefused catch (error) {
      _writeError(client, 'action_refused', error.message);
    } on Object {
      _writeError(client, 'project_operation_failed');
    }
    try {
      await client.flush();
    } on Object {
      // Peer closed.
    }
  }

  /// Synchronously unlinks socket and token while [_dirFd] is still open.
  void unlinkNow() {
    for (final name in const [_socketName, _tokenName]) {
      try {
        _io.unlinkAt(_dirFd, name);
      } on FileSystemException {
        // Already removed or dir closed.
      }
    }
  }

  /// Closes the listener, drops client connections, and unlinks socket/token.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _sub.cancel();
    await _server.close();
    for (final client in _clients.toList()) {
      client.destroy();
    }
    _clients.clear();
    unlinkNow();
  }
}

/// Client proxy to the active owner's private [ProjectIpcServer].
final class ProjectIpcClient {
  const ProjectIpcClient._();

  static Future<Map<String, dynamic>> call(
    String dataDirectory,
    String operation,
    Map<String, dynamic> params, {
    bool refresh = false,
    Posix? posix,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (!Platform.isLinux) throw const ProjectIpcUnavailable();
    final io = posix ?? Posix();
    final dir = p.join(dataDirectory, 'ai-project-center');
    final dirStat = io.lstatOwn(dir);
    if (dirStat == null ||
        dirStat.mode & 0xf000 != 0x4000 ||
        dirStat.uid != io.uid ||
        dirStat.mode & 0x1ff != 0x1c0) {
      throw const ProjectIpcUnavailable();
    }
    final int dirFd;
    try {
      dirFd = io.openAt(-100, dir, Posix.directory | Posix.noFollow);
    } on FileSystemException {
      throw const ProjectIpcUnavailable();
    }
    final String token;
    try {
      final tokenFd = io.openAt(
        dirFd,
        _tokenName,
        Posix.noFollow | Posix.nonBlock,
      );
      try {
        final st = io.statFull(tokenFd);
        if (st.mode & 0xf000 != 0x8000 ||
            st.uid != io.uid ||
            st.nlink != 1 ||
            st.size > 128) {
          throw const ProjectIpcUnavailable();
        }
        token = utf8.decode(io.readDescriptor(tokenFd, 128)).trim();
      } finally {
        io.close(tokenFd);
      }
    } on FileSystemException {
      throw const ProjectIpcUnavailable();
    } finally {
      io.close(dirFd);
    }
    if (token.isEmpty) throw const ProjectIpcUnavailable();

    final socketPath = p.join(dir, _socketName);
    final sockStat = io.lstatOwn(socketPath);
    if (sockStat == null ||
        sockStat.mode & 0xf000 != 0xc000 ||
        sockStat.uid != io.uid) {
      throw const ProjectIpcUnavailable();
    }

    final Socket socket;
    try {
      socket = await Socket.connect(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
        timeout: const Duration(seconds: 3),
      );
    } on Object {
      throw const ProjectIpcUnavailable();
    }
    final timer = Timer(timeout, socket.destroy);
    try {
      socket.writeln(
        jsonEncode({
          'token': token,
          'operation': operation,
          'params': params,
          if (refresh) 'refresh': true,
        }),
      );
      await socket.flush().timeout(timeout);
      final bytes = <int>[];
      var foundNewline = false;
      await for (final chunk in socket) {
        for (final byte in chunk) {
          if (byte == 10) {
            foundNewline = true;
            break;
          }
          if (bytes.length >= _maxResponseBytes) {
            throw const ProjectIpcUnavailable();
          }
          bytes.add(byte);
        }
        if (foundNewline) break;
      }
      if (!foundNewline && bytes.isEmpty) {
        throw const ProjectIpcUnavailable();
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) throw const ProjectIpcUnavailable();
      final error = decoded['error'];
      if (error is Map) {
        final code = error['code'] as String? ?? 'project_operation_failed';
        final message = error['message'] as String?;
        if (code == 'invalid_request') {
          throw FormatException(message ?? 'Invalid request');
        }
        throw ServiceError(code, message);
      }
      final result = decoded['result'];
      if (result is! Map) throw const ProjectIpcUnavailable();
      return Map<String, dynamic>.from(result);
    } on ServiceError {
      rethrow;
    } on FormatException {
      rethrow;
    } on Object {
      throw const ProjectIpcUnavailable();
    } finally {
      timer.cancel();
      try {
        await socket.close();
      } on Object {
        // Ignore close errors before destroying.
      }
      socket.destroy();
    }
  }
}
