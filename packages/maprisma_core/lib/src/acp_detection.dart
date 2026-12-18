import 'package:path/path.dart' as p;

import 'adapters.dart';
import 'desktop.dart' show whichIn;
import 'scan_files.dart';

/// Read-only Agent Client Protocol (ACP) readiness for an agent adapter.
///
/// Never executes external binaries during map scans; checks only the
/// adapter's declared `[acp]` metadata, installation state, and optional
/// companion adapter binary presence on `PATH`.
Map<String, dynamic> detectAgentAcp(
  Adapter adapter, {
  required bool installed,
  required Map<String, String> environment,
}) {
  final acp = adapter.table('acp');
  if (acp.isEmpty) {
    return const {'supported': false, 'ready': false};
  }
  final argv = [
    for (final word in acp['argv'] as List? ?? const [])
      if (word is String) word,
  ];
  final companion = acp['companion'] as String?;
  final caps = <String, bool>{
    for (final entry in (acp['capabilities'] as Map? ?? const {}).entries)
      if (entry.key is String && entry.value is bool)
        entry.key as String: entry.value as bool,
  };
  final pathEnv = environment['PATH'] ?? '';
  final companionFound = companion == null || companion.isEmpty
      ? installed
      : (whichIn(companion, pathEnv) != null);
  final ready = installed && argv.isNotEmpty && companionFound;
  final projectEnforced = acp['project_enforced'] == true;
  return {
    'supported': true,
    'ready': ready,
    'project_enforced': projectEnforced,
    'argv': argv,
    if (companion != null && companion.isNotEmpty) 'companion': companion,
    'protocol_version': acp['protocol_version'] as int? ?? 1,
    'capabilities': caps,
  };
}

/// Read-only filesystem inspection for ACP host clients (editors/IDEs).
///
/// Uses only [ScanFiles] bounded reads without executing external binaries or
/// touching credentials.
List<Map<String, dynamic>> detectAcpClients(ScanFiles files) {
  final clients = <Map<String, dynamic>>[];

  final zedJson = files.json('~/.config/zed/settings.json');
  final hasZedConfig =
      zedJson.containsKey('agent_servers') || zedJson.containsKey('agent');
  if (hasZedConfig || files.exists('~/.config/zed')) {
    clients.add({'id': 'zed', 'name': 'Zed', 'configured': hasZedConfig});
  }

  final nvimLazy = files.list('~/.local/share/nvim/lazy', limit: 200);
  final nvimAcp = nvimLazy.any((entry) {
    final name = p.basename(entry).toLowerCase();
    return name.contains('avante') ||
        name.contains('codecompanion') ||
        name.contains('acp');
  });
  if (nvimAcp || files.exists('~/.config/nvim')) {
    clients.add({'id': 'neovim', 'name': 'Neovim', 'configured': nvimAcp});
  }

  final jetbrainsDirs = files.list('~/.config/JetBrains', limit: 64);
  if (jetbrainsDirs.isNotEmpty) {
    clients.add({
      'id': 'jetbrains',
      'name': 'JetBrains IDEs',
      'configured': false,
    });
  }

  for (final (id, name, dir) in const [
    ('vscode', 'VS Code', '~/.vscode/extensions'),
    ('cursor', 'Cursor', '~/.cursor/extensions'),
  ]) {
    final exts = files.list(dir, limit: 300);
    if (exts.isNotEmpty) {
      final configured = exts.any(
        (entry) => p.basename(entry).toLowerCase().contains('acp'),
      );
      clients.add({'id': id, 'name': name, 'configured': configured});
    }
  }

  return clients;
}
