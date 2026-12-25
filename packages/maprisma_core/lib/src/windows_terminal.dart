import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'identity.dart';

final windowsBridge = DynamicLibrary.open(_bridgePath());

String _bridgePath() {
  const name = 'maprisma_windows.dll';
  final bundled = p.join(appFolder(), name);
  if (!{
        'dart.exe',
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
  return library
      .resolve('../../../flutter_app/build/windows/x64/runner/Release/$name')
      .toFilePath();
}

typedef _String = Pointer<Utf16>;
final _start = windowsBridge
    .lookupFunction<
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
    >('terminal_start');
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

(Pointer<Void>, int) startWindowsTerminal(
  List<String> argv,
  String cwd,
  Map<String, String> env,
  String? stdinFile,
) => using((arena) {
  final keys = env.keys.toList()
    ..sort((a, b) => a.toUpperCase().compareTo(b.toUpperCase()));
  final block = [for (final key in keys) '$key=${env[key]}'].join('\x00');
  final id = arena<Uint32>();
  _String native(String s) => s.toNativeUtf16(allocator: arena);
  final handle = _start(
    native(argv.first),
    native(argv.map(_quote).join(' ')),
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
  if (_external(
        native(argv.first),
        native(argv.map(_quote).join(' ')),
        native(cwd),
        native('$block\x00'),
      ) ==
      0) {
    throw const FileSystemException('Cannot open Windows console');
  }
});
