import 'dart:io';
import 'package:path/path.dart' as p;
import 'scan_files.dart';

/// Metadata only. Share the work budget across all members of one set.
/// A symlinked attachment is resolved by inventory before it reaches us.
class SkillContent {
  SkillContent(this.files, {this.remaining = 4096});
  final ScanFiles files;
  int remaining;

  Map<String, dynamic> measure(String root) {
    var count = 0, bytes = 0, partial = false;
    int? instructions;
    final kinds = {'scripts': 0, 'references': 0, 'assets': 0};
    void visit(String dir, int depth) {
      if (remaining <= 0 || depth > 8) {
        partial = true;
        return;
      }
      try {
        final entries = listDirectory(
          files.posix,
          dir,
          limit: remaining + 1,
          allowRootOwned: true,
          rethrowUnreadable: true,
        );
        // Reserve this directory's share before descending.
        if (entries.length > remaining) partial = true;
        final batch = entries.take(remaining).toList();
        remaining -= batch.length;
        for (final entry in batch) {
          final type = FileSystemEntity.typeSync(entry, followLinks: false);
          if (type == FileSystemEntityType.directory) {
            visit(entry, depth + 1);
          } else if (type == FileSystemEntityType.file &&
              !ScanFiles.credentialNames.contains(
                p.basename(entry).toLowerCase(),
              )) {
            final size = File(entry).lengthSync();
            count++;
            bytes += size;
            final relative = p.relative(entry, from: root);
            if (relative == 'SKILL.md') instructions = size;
            final parts = p.split(relative);
            if (parts.length > 1 && kinds.containsKey(parts.first)) {
              kinds[parts.first] = kinds[parts.first]! + 1;
            }
          } else {
            partial = true;
          }
        }
      } on FileSystemException {
        partial = true;
      }
    }

    visit(root, 0);
    return {
      'instructions': instructions,
      'bytes': bytes,
      'files': count,
      'partial': partial || instructions == null,
      ...kinds,
    };
  }
}
