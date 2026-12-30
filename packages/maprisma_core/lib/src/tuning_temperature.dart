import 'dart:io';

/// Linux hwmon reports millidegrees. These are conservative workload cutoffs,
/// independent of firmware shutdown policies. Sensor access is best effort.
bool tuningTooHot({String root = '/sys/class/hwmon'}) {
  String read(String path) {
    try {
      return File(path).readAsStringSync().trim();
    } on FileSystemException {
      return '';
    }
  }

  try {
    for (final device in Directory(root).listSync()) {
      final name = read('${device.path}/name');
      final gpu = name == 'amdgpu' || name == 'nouveau';
      if (!gpu &&
          !const {
            'k10temp',
            'zenpower',
            'coretemp',
            'x86_pkg_temp',
          }.contains(name)) {
        continue;
      }
      for (final sensor in Directory(device.path).listSync()) {
        if (!RegExp(r'/temp\d+_input$').hasMatch(sensor.path)) continue;
        final now = int.tryParse(read(sensor.path));
        if (now == null) continue;
        final crit = int.tryParse(
          read(sensor.path.replaceFirst(RegExp('input\$'), 'crit')),
        );
        final cutoff = gpu ? 95000 : 85000;
        if (now >= cutoff ||
            crit != null && crit >= 50000 && now >= crit - 10000) {
          return true;
        }
      }
    }
  } on FileSystemException {
    // The device or the hwmon directory may disappear between samples.
  }
  return false;
}
