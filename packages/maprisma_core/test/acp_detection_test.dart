import 'dart:io';

import 'package:maprisma_core/src/acp_detection.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('detectAgentAcp checks binary & companion read-only', () {
    final temp = Directory.systemTemp.createTempSync('acp-detect-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final binDir = Directory(p.join(temp.path, 'bin'))..createSync();
    final builtin = builtinAdapters();
    final gemini = builtin.firstWhere((a) => a.command == 'gemini');
    final claude = builtin.firstWhere((a) => a.command == 'claude');

    expect(
      detectAgentAcp(
        gemini,
        installed: false,
        environment: {'PATH': binDir.path},
      ),
      {
        'supported': true,
        'ready': false,
        'project_enforced': false,
        'argv': ['gemini', '--acp'],
        'protocol_version': 1,
        'capabilities': {
          'file_read': true,
          'file_write': true,
          'terminal': true,
          'mcp_pass_through': true,
        },
      },
    );
    expect(
      detectAgentAcp(
        gemini,
        installed: true,
        environment: {'PATH': binDir.path},
      )['ready'],
      isTrue,
    );

    // Claude requires its companion ACP bridge on PATH.
    expect(
      detectAgentAcp(
        claude,
        installed: true,
        environment: {'PATH': binDir.path},
      )['ready'],
      isFalse,
    );
    final companionName = Platform.isWindows
        ? 'claude-code-acp.exe'
        : 'claude-code-acp';
    final companion = File(p.join(binDir.path, companionName))
      ..writeAsStringSync('#!/bin/sh\nexit 0\n');
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['755', companion.path]);
    }
    expect(
      detectAgentAcp(
        claude,
        installed: true,
        environment: {'PATH': binDir.path},
      )['ready'],
      isTrue,
    );
    final modern = companion.renameSync(
      companion.path.replaceFirst('claude-code-acp', 'claude-agent-acp'),
    );
    final detected = detectAgentAcp(
      claude,
      installed: true,
      environment: {'PATH': modern.parent.path},
    );
    expect(detected['ready'], isTrue);
    expect(detected['argv'], ['claude-agent-acp']);
    expect(detected['project_enforced'], isFalse);
  });

  test(
    'detectAcpClients inspects Zed, Neovim, JetBrains, and VS Code configs',
    () {
      final temp = Directory.systemTemp.createTempSync('acp-clients-test-');
      addTearDown(() => temp.deleteSync(recursive: true));

      Directory(p.join(temp.path, '.config/zed')).createSync(recursive: true);
      File(p.join(temp.path, '.config/zed/settings.json')).writeAsStringSync(
        '{"agent_servers": {"claude": {"command": "claude-code-acp"}}}',
      );
      Directory(
        p.join(temp.path, '.local/share/nvim/lazy/avante.nvim'),
      ).createSync(recursive: true);
      Directory(
        p.join(temp.path, '.vscode/extensions/vendor.acp-client-0.1.0'),
      ).createSync(recursive: true);

      final identity = AppIdentity(environment: {'HOME': temp.path});
      final clients = detectAcpClients(ScanFiles(identity));
      expect(clients, [
        {'id': 'zed', 'name': 'Zed', 'configured': true},
        {'id': 'neovim', 'name': 'Neovim', 'configured': true},
        {'id': 'vscode', 'name': 'VS Code', 'configured': true},
      ]);
    },
  );

  test('detectAgentAcp and detectAcpClients accept mixed-case Path env', () {
    final temp = Directory.systemTemp.createTempSync('acp-win-env-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final binDir = Directory(p.join(temp.path, 'bin'))..createSync();
    final companionName = Platform.isWindows
        ? 'claude-code-acp.exe'
        : 'claude-code-acp';
    final companion = File(p.join(binDir.path, companionName))
      ..writeAsStringSync('#!/bin/sh\nexit 0\n');
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['755', companion.path]);
    }
    final claude = builtinAdapters().firstWhere((a) => a.command == 'claude');

    expect(
      detectAgentAcp(
        claude,
        installed: true,
        environment: {'Path': binDir.path},
      )['ready'],
      Platform.isWindows,
    );

    final identity = AppIdentity(
      environment: {'HOME': temp.path, 'Path': binDir.path},
    );
    expect(
      detectAcpClients(ScanFiles(identity), environment: identity.environment),
      isEmpty,
    );
  });
}
