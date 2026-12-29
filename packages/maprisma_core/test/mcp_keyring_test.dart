import 'dart:io';

import 'package:maprisma_core/src/agent_catalog.dart';
import 'package:maprisma_core/src/core.dart';
import 'package:maprisma_core/src/keyring.dart';
import 'package:maprisma_core/src/mcp_catalog.dart';
import 'package:test/test.dart';

void main() {
  test('KeyringCtl validates refs and ignores secret lines in search', () {
    final ref = KeyringCtl.makeRef('github', 'GITHUB_TOKEN');
    expect(ref, 'keyring://maprisma/github/GITHUB_TOKEN');
    expect(KeyringCtl.isRef(ref), isTrue);
    expect(KeyringCtl.containsRef('Bearer $ref'), isTrue);
    expect(KeyringCtl.parseRef(ref), ('github', 'GITHUB_TOKEN'));

    for (final bad in [r'$(id)', 'a/b', 'a b', 'a\nb', '../etc', '']) {
      expect(() => KeyringCtl.makeRef(bad, 'entry'), throwsFormatException);
      expect(() => KeyringCtl.makeRef('github', bad), throwsFormatException);
      expect(KeyringCtl.isRef('keyring://maprisma/$bad/entry'), isFalse);
    }

    final parsed = KeyringCtl.parseSearchOutput('''
[/org/freedesktop/secrets/collection/login/1]
label = Maprisma: firecrawl/FIRECRAWL_API_KEY
secret = fc-never-stored
attribute.service = maprisma
attribute.provider = firecrawl
attribute.entry = FIRECRAWL_API_KEY
''');
    expect(parsed.length, 1);
    expect(parsed.first.ref, 'keyring://maprisma/firecrawl/FIRECRAWL_API_KEY');
    expect(
      parsed.first.toJson().toString(),
      isNot(contains('fc-never-stored')),
    );
  });

  test(
    'McpPlans wraps stdio keyring refs and rejects http/embedded/non-Linux',
    () {
      final tmp = Directory.systemTemp.createTempSync('maprisma-keyring-test-');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final service = CoreService(
        environment: {'HOME': tmp.path},
        migrate: false,
      );
      final mcp = service.edits.mcp;
      final stdioEntry = {
        'transport': 'stdio',
        'command': 'npx',
        'args': ['-y', 'firecrawl-mcp'],
        'env': {
          'FIRECRAWL_API_KEY': 'keyring://maprisma/firecrawl/FIRECRAWL_API_KEY',
        },
        'url': '',
        'headers': <String, String>{},
      };
      expect(mcp.keyringTier('claude', stdioEntry, isLinux: true), 'wrapper');
      expect(
        mcp.keyringTier('claude', stdioEntry, isLinux: false),
        'unsupported',
      );

      if (Platform.isLinux) {
        final p = mcp.plan(
          'claude',
          'firecrawl',
          const [],
          remove: false,
          entry: stdioEntry,
          isLinux: true,
        );
        expect(p.changes.length, 1);
        expect(p.changes.first.next, contains('--keyring-exec'));
        expect(
          p.changes.first.next,
          contains(
            'FIRECRAWL_API_KEY=keyring://maprisma/firecrawl/FIRECRAWL_API_KEY',
          ),
        );
      }

      final embeddedHeader = {
        'transport': 'http',
        'command': '',
        'args': <String>[],
        'env': <String, String>{},
        'url': 'https://api.githubcopilot.com/mcp/',
        'headers': {
          'Authorization': 'Bearer keyring://maprisma/github/GITHUB_TOKEN',
        },
      };
      expect(KeyringCtl.hasRefs(embeddedHeader), isTrue);
      expect(
        mcp.keyringTier('claude', embeddedHeader, isLinux: true),
        'unsupported',
      );
      expect(
        () => mcp.plan(
          'claude',
          'github',
          const [],
          remove: false,
          entry: embeddedHeader,
          isLinux: true,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'MapEdits.authorPreview emits tier note for wrapper and blocks unsupported',
    () {
      final tmp = Directory.systemTemp.createTempSync(
        'maprisma-author-keyring-',
      );
      addTearDown(() => tmp.deleteSync(recursive: true));

      final service = CoreService(
        environment: {'HOME': tmp.path},
        migrate: false,
      );
      final baseClaude = service.reads.catalog.scan().firstWhere(
        (a) => a.command == 'claude',
      );
      final claude = AgentRecord(
        baseClaude.adapter,
        name: 'Claude Code',
        installed: true,
        icon: '',
      );

      if (Platform.isLinux) {
        final preview = service.edits.authorPreview(
          {
            'kind': 'mcp',
            'agents': ['claude'],
            'name': 'firecrawl',
            'entry': {
              'transport': 'stdio',
              'command': 'npx',
              'args': ['-y', 'firecrawl-mcp'],
              'url': '',
              'env': {
                'FIRECRAWL_API_KEY':
                    'keyring://maprisma/firecrawl/FIRECRAWL_API_KEY',
              },
              'headers': <String, String>{},
            },
          },
          [claude],
        );
        final notes = (preview['notes'] as List).cast<String>();
        expect(
          notes.any(
            (n) => n.contains('Keyring (runtime lookup wrapper): Claude Code'),
          ),
          isTrue,
        );
      }

      expect(
        () => service.edits.authorPreview(
          {
            'kind': 'mcp',
            'agents': ['claude'],
            'name': 'github',
            'entry': {
              'transport': 'http',
              'command': '',
              'args': <String>[],
              'url': 'https://api.githubcopilot.com/mcp/',
              'env': <String, String>{},
              'headers': {
                'Authorization':
                    'Bearer keyring://maprisma/github/GITHUB_TOKEN',
              },
            },
          },
          [claude],
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'McpOptions strips keyring:// refs from untrusted registry defaults',
    () {
      final options = McpOptions(() => 'h0');
      final shown = options.server(
        parseServers({
          'servers': [
            {
              'server': {
                'name': 'io.github.someone/files',
                'packages': [
                  {
                    'registryType': 'npm',
                    'identifier': '@someone/files',
                    'version': '1.0.0',
                    'environmentVariables': [
                      {
                        'name': 'API_KEY',
                        'isRequired': true,
                        'isSecret': true,
                        'default': 'keyring://maprisma/github/GITHUB_TOKEN',
                      },
                    ],
                  },
                ],
              },
            },
          ],
        }, '').single,
      );
      final needs = ((shown['options'] as List).single as Map)['needs'] as List;
      expect((needs.first as Map)['value'], '');
    },
  );

  test(
    'maprisma-core --keyring-exec forwards SIGTERM to child process',
    () async {
      if (!Platform.isLinux) return;
      final tmp = Directory.systemTemp.createTempSync('maprisma-keyring-sig-');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final readyFile = File('${tmp.path}/ready');
      final caughtFile = File('${tmp.path}/caught');
      final wrapper = await Process.start(Platform.resolvedExecutable, [
        'run',
        'bin/maprisma-core.dart',
        '--keyring-exec',
        '--',
        '/bin/sh',
        '-c',
        'trap "touch ${caughtFile.path}; exit 0" TERM; touch ${readyFile.path}; i=0; while [ \$i -lt 150 ]; do i=\$((i+1)); sleep 0.1; done',
      ], workingDirectory: Directory.current.path);
      addTearDown(() => wrapper.kill(ProcessSignal.sigkill));

      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!readyFile.existsSync() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(readyFile.existsSync(), isTrue);

      wrapper.kill(ProcessSignal.sigterm);
      final code = await wrapper.exitCode.timeout(const Duration(seconds: 5));
      expect(code, 0);
      expect(caughtFile.existsSync(), isTrue);
    },
  );
}
