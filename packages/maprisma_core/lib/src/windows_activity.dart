import 'dart:ffi';
import 'windows_terminal.dart' show windowsBridge;
import 'package:ffi/ffi.dart';

// WTS_PROCESS_INFOW from wtsapi32.h.
final class _Process extends Struct {
  @Uint32()
  external int session;
  @Uint32()
  external int pid;
  external Pointer<Utf16> name;
  external Pointer<Void> sid;
}

final _wts = DynamicLibrary.open('wtsapi32.dll');
final _kernel = DynamicLibrary.open('kernel32.dll');
final _enumerate = _wts
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Uint32,
        Uint32,
        Pointer<Pointer<_Process>>,
        Pointer<Uint32>,
      ),
      int Function(int, int, int, Pointer<Pointer<_Process>>, Pointer<Uint32>)
    >('WTSEnumerateProcessesW');
final _free = _wts
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'WTSFreeMemory',
    );
final _session = _kernel
    .lookupFunction<
      Int32 Function(Uint32, Pointer<Uint32>),
      int Function(int, Pointer<Uint32>)
    >('ProcessIdToSessionId');
final _open = _kernel
    .lookupFunction<
      IntPtr Function(Uint32, Int32, Uint32),
      int Function(int, int, int)
    >('OpenProcess');
final _close = _kernel
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
final _times = _kernel
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      ),
      int Function(
        int,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      )
    >('GetProcessTimes');

typedef WindowsAgent = ({
  String name,
  int pid,
  int cpu,
  int birth,
  double started,
});

List<WindowsAgent> windowsAgents(Set<String> names, int currentPid) => using((
  arena,
) {
  final list = arena<Pointer<_Process>>(),
      count = arena<Uint32>(),
      session = arena<Uint32>();
  final result = <WindowsAgent>[];
  if (_session(currentPid, session) == 0 ||
      _enumerate(0, 0, 1, list, count) == 0) {
    return result;
  }
  final times = arena<Uint64>(4);
  try {
    for (var i = 0; i < count.value; i++) {
      final process = (list.value + i).ref;
      if (process.session != session.value || process.name == nullptr) continue;
      final image = process.name.toDartString().toLowerCase();
      final name = image
          .replaceFirst(
            RegExp(r'-(?:x86_64|aarch64)-pc-windows-msvc(?=\.exe$)'),
            '',
          )
          .replaceFirst(RegExp(r'\.exe$'), '');
      if (!names.contains(name)) continue;
      final handle = _open(0x1000, 0, process.pid);
      if (handle == 0) continue;
      try {
        if (_times(handle, times, times + 1, times + 2, times + 3) != 0) {
          result.add((
            name: name,
            pid: process.pid,
            cpu: times[2] + times[3],
            birth: times[0],
            started: times[0] / 1e7 - 11644473600,
          ));
        }
      } finally {
        _close(handle);
      }
    }
  } finally {
    _free(list.value.cast());
  }
  return result;
});

final windowsParent = windowsBridge
    .lookupFunction<Uint32 Function(Uint32), int Function(int)>('owned_parent');
