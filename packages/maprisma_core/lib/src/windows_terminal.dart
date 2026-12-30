import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'identity.dart';

final _getSystemDirectory = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Uint32 Function(Pointer<Utf16>, Uint32),
      int Function(Pointer<Utf16>, int)
    >('GetSystemDirectoryW');
final String windowsSystemDirectory = using((arena) {
  final length = _getSystemDirectory(nullptr, 0);
  if (length == 0) {
    throw const FileSystemException('Cannot locate Windows system directory');
  }
  final buffer = arena<Uint16>(length).cast<Utf16>();
  final written = _getSystemDirectory(buffer, length);
  if (written == 0 || written >= length) {
    throw const FileSystemException('Cannot locate Windows system directory');
  }
  return buffer.toDartString(length: written);
});

final windowsBridge = DynamicLibrary.open(
  windowsLibraryPath('maprisma_windows.dll'),
);

String windowsLibraryPath(String name) {
  final bundled = p.join(appFolder(), name);
  if (!{
        'dart.exe',
        'flutter_tester.exe',
        'dartvm.exe',
        'dartaotruntime.exe',
      }.contains(p.basename(Platform.resolvedExecutable).toLowerCase()) ||
      File(bundled).existsSync()) {
    return bundled;
  }
  // Source-based tests run from the SDK, outside the Flutter bundle.
  final library = Isolate.resolvePackageUriSync(
    Uri.parse('package:maprisma_core/maprisma_core.dart'),
  );
  if (library == null || library.scheme != 'file') return bundled;
  for (final mode in ['Release', 'Debug', 'Profile']) {
    final path = library
        .resolve('../../../flutter_app/build/windows/x64/runner/$mode/$name')
        .toFilePath();
    if (File(path).existsSync()) return path;
  }
  return bundled;
}

typedef _String = Pointer<Utf16>;
typedef _Start =
    Pointer<Void> Function(
      _String,
      _String,
      _String,
      _String,
      _String,
      Pointer<Uint32>,
    );
final _start = _lookupStart('terminal_start');
final _rpcStart = _lookupStart('rpc_start');
_Start _lookupStart(String name) =>
    windowsBridge.lookupFunction<
      Pointer<Void> Function(
        _String,
        _String,
        _String,
        _String,
        _String,
        Pointer<Uint32>,
      ),
      Pointer<Void> Function(
        _String,
        _String,
        _String,
        _String,
        _String,
        Pointer<Uint32>,
      )
    >(name);
final windowsPoll = windowsBridge
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'terminal_poll',
    );
final windowsRead = windowsBridge
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32),
      int Function(Pointer<Void>, Pointer<Uint8>, int)
    >('terminal_read');
final windowsWrite = windowsBridge
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32),
      int Function(Pointer<Void>, Pointer<Uint8>, int)
    >('terminal_write');
final windowsTerminalContains = windowsBridge
    .lookupFunction<
      Int32 Function(Pointer<Void>, Uint32, Uint64),
      int Function(Pointer<Void>, int, int)
    >('terminal_contains');
final windowsResize = windowsBridge
    .lookupFunction<
      Void Function(Pointer<Void>, Int16, Int16),
      void Function(Pointer<Void>, int, int)
    >('terminal_resize');
final windowsStop = windowsBridge
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'terminal_stop',
    );

String _quote(String arg) {
  final escaped = arg.replaceAllMapped(
    RegExp(r'(\\*)"'),
    (m) => m[1]! + m[1]! + r'\"',
  );
  final tail = escaped.replaceFirstMapped(
    RegExp(r'\\+$'),
    (m) => m[0]! + m[0]!,
  );
  return '"$tail"';
}

(String, String) _windowsCommand(List<String> argv) {
  if (!const {'.cmd', '.bat'}.contains(p.extension(argv.first).toLowerCase())) {
    return (argv.first, argv.map(_quote).join(' '));
  }
  // Batch wrappers receive parsed command text. Refuse quotes, expansion
  // markers and control characters that cannot travel literally through cmd.
  if (argv.any((arg) => RegExp(r'["%!\x00-\x1f]').hasMatch(arg))) {
    throw const FormatException('Unsupported character in batch command');
  }
  final cmd = p.join(windowsSystemDirectory, 'cmd.exe');
  final words = argv.map((arg) => '"$arg"').join(' ');
  return (cmd, '"$cmd" /d /v:off /s /c "$words"');
}

(Pointer<Void>, int) startWindowsTerminal(
  List<String> argv,
  String cwd,
  Map<String, String> env,
  String? stdinFile, {
  bool rpc = false,
}) => using((arena) {
  final keys = env.keys.toList()
    ..sort((a, b) => a.toUpperCase().compareTo(b.toUpperCase()));
  final block = [for (final key in keys) '$key=${env[key]}'].join('\x00');
  final id = arena<Uint32>();
  _String native(String s) => s.toNativeUtf16(allocator: arena);
  final (program, command) = _windowsCommand(argv);
  final handle = (rpc ? _rpcStart : _start)(
    native(program),
    native(command),
    native(cwd),
    native('$block\x00'),
    stdinFile == null ? nullptr : native(stdinFile),
    id,
  );
  if (handle == nullptr) {
    throw const FileSystemException('Cannot start Windows terminal');
  }
  return (handle, id.value);
});

final _external = windowsBridge
    .lookupFunction<
      Int32 Function(_String, _String, _String, _String),
      int Function(_String, _String, _String, _String)
    >('terminal_external');
void openWindowsConsole(
  List<String> argv,
  String cwd,
  Map<String, String> env,
) => using((arena) {
  final keys = env.keys.toList()
    ..sort((a, b) => a.toUpperCase().compareTo(b.toUpperCase()));
  final block = [for (final key in keys) '$key=${env[key]}'].join('\x00');
  _String native(String s) => s.toNativeUtf16(allocator: arena);
  final (program, command) = _windowsCommand(argv);
  if (_external(
        native(program),
        native(command),
        native(cwd),
        native('$block\x00'),
      ) ==
      0) {
    throw const FileSystemException('Cannot open Windows console');
  }
});
