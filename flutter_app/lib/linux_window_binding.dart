import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// GTK can dispose the OpenGL renderer while Flutter is presenting a frame
/// (task 148). Stop submitting frames only after the user and service have
/// committed to closing. A hidden or background window can still be reopened.
class LinuxWindowBinding extends WidgetsFlutterBinding {
  bool _stopping = false;

  @override
  bool get sendFramesToEngine => !_stopping && super.sendFramesToEngine;

  Future<void> finishFrame() async {
    _stopping = true;
    // endOfFrame only waits for the UI thread. A tiny offscreen picture
    // queues work on the raster thread even without a visible window.
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff000000), ui.BlendMode.src);
    final picture = recorder.endRecording();
    try {
      (await picture.toImage(1, 1)).dispose();
    } finally {
      picture.dispose();
    }
  }

  // The Linux engine can have two frames pending and yields between them.
  // Time out each wait separately so a late completion can only dispose its
  // resources, never queue more work after GTK starts destroying the view.
  static Future<void> drain(Future<void> Function() finishFrame) async {
    try {
      for (var i = 0; i < 2; i++) {
        await finishFrame().timeout(const Duration(milliseconds: 500));
      }
    } catch (_) {
      // A failed or unresponsive renderer must not trap a closed app.
    }
  }
}
