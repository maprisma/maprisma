import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'windows_config.dart';
import 'windows_terminal.dart';

final _available = windowsBridge
    .lookupFunction<Int32 Function(), int Function()>('dictation_available');
final _start = windowsBridge
    .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
      'dictation_start',
    );
final _close = windowsBridge
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'dictation_close',
    );
final _read = windowsBridge
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32, Int32),
      int Function(Pointer<Void>, Pointer<Uint8>, int, int)
    >('dictation_read');

bool windowsMicrophoneAvailable() {
  try {
    return _available() != 0;
  } on ArgumentError {
    return false;
  }
}

abstract interface class MicrophoneInput {
  List<int> read(bool finish);
  void close();
}

final class _WinInput implements MicrophoneInput, Finalizable {
  static final _finalizer = NativeFinalizer(
    windowsBridge.lookup<NativeFunction<Void Function(Pointer<Void>)>>(
      'dictation_close',
    ),
  );
  static const capacity = 16 * 16000;
  final _handle = _start();
  late final _bytes = calloc<Uint8>(capacity);
  _WinInput() {
    if (_handle == nullptr) {
      throw const FileSystemException('Microphone unavailable');
    }
    _finalizer.attach(this, _handle, detach: this);
  }

  @override
  List<int> read(bool finish) {
    final count = _read(_handle, _bytes, capacity, finish ? 1 : 0);
    if (count < 0) throw const FileSystemException('Capture interrupted');
    return _bytes.asTypedList(count);
  }

  @override
  void close() {
    _finalizer.detach(this);
    _close(_handle);
    calloc.free(_bytes);
  }
}

/// Keep only a short queue in memory. Publish the WAV header on a clean stop.
final class WindowsRecording {
  WindowsRecording._(this._file, this._input) {
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      try {
        _drain(false);
      } on Object {
        cancel();
      }
    });
  }
  final RandomAccessFile _file;
  final MicrophoneInput _input;
  late final Timer _timer;
  var _length = 0;
  var _closed = false;

  static WindowsRecording start(
    String path,
    MicrophoneInput Function()? source,
  ) {
    createWindowsConfig(path, bytes: Uint8List(44));
    final file = File(path).openSync(mode: FileMode.writeOnly);
    try {
      file.writeFromSync(Uint8List(44));
      return WindowsRecording._(file, source?.call() ?? _WinInput());
    } catch (_) {
      file.closeSync();
      rethrow;
    }
  }

  void _drain(bool finish) {
    final bytes = _input.read(finish);
    if (bytes.isEmpty) return;
    if (bytes.length.isOdd || _length + bytes.length > 0xffffffff - 36) {
      throw const FileSystemException('Invalid capture size');
    }
    _file.writeFromSync(bytes);
    _length += bytes.length;
  }

  bool finish() {
    if (_closed) return false;
    try {
      _drain(true);
      if (_length == 0) return false;
      final data = ByteData(44);
      void word(int offset, int value) =>
          data.setUint32(offset, value, Endian.little);
      word(0, 0x46464952); // RIFF
      word(4, _length + 36);
      word(8, 0x45564157); // WAVE
      word(12, 0x20746d66); // fmt
      word(16, 16);
      word(20, 0x10001); // PCM, mono
      word(24, 16000);
      word(28, 32000);
      word(32, 0x100002); // two-byte frames, 16 bits
      word(36, 0x61746164); // data
      word(40, _length);
      _file.setPositionSync(0);
      _file.writeFromSync(data.buffer.asUint8List());
      return true;
    } finally {
      cancel();
    }
  }

  void cancel() {
    if (_closed) return;
    _closed = true;
    _timer.cancel();
    try {
      _input.close();
    } finally {
      _file.closeSync();
    }
  }
}
