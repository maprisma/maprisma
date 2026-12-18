import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/security_plans.dart';
import 'package:maprisma_core/src/security_reports.dart';
import 'package:maprisma_core/src/service_i18n.dart';
import 'package:maprisma_core/src/settings.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory home;
  late SecurityReports reports;
  late ConfigFiles config;
  late Map<String, Adapter> adapters;

  setUp(() {
    home = Directory.systemTemp.createTempSync('maprisma-security-');
    final identity = AppIdentity(environment: {'HOME': home.path, 'LANG': 'C'});
    final posix = Posix();
    final files = ScanFiles(identity, posix: posix);
    reports = SecurityReports(
      files,
      ServiceI18n(identity, SettingsStore(identity)),
    );
    config = ConfigFiles(posix, home.path);
    adapters = {for (final a in builtinAdapters()) a.command: a};
  });

  tearDown(() => home.deleteSync(recursive: true));

  void write(String rel, String text) {
    final file = File(p.join(home.path, rel));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(text);
  }

  test(
    'agy boolean settings are typed, sandboxed, and editable as booleans',
    () {
      write(
        '.gemini/antigravity-cli/settings.json',
        jsonEncode({
          'toolPermission': 'proceed-in-sandbox',
          'enableTerminalSandbox': true,
          'allowNonWorkspaceAccess': false,
        }),
      );
      final report = reports.agent(adapters['agy']!);
      final sandbox = (report['settings'] as List).cast<Map>().firstWhere(
        (s) => s['key'] == 'enableTerminalSandbox',
      );
      final outside = (report['settings'] as List).cast<Map>().firstWhere(
        (s) => s['key'] == 'allowNonWorkspaceAccess',
      );
      expect(sandbox['current'], isTrue);
      expect(outside['current'], isFalse);
      final titles = [for (final r in report['risks'] as List) r['title']];
      expect(titles, isNot(contains('Acts on its own without a sandbox')));
      expect(titles, isNot(contains('Works with your rights')));

      final plan = securityPlan(
        report,
        'agy',
        'allowNonWorkspaceAccess',
        true,
        config,
      );
      final updated = jsonDecode(plan.changes.single.next) as Map;
      expect(updated['allowNonWorkspaceAccess'], isTrue);
      expect(updated['enableTerminalSandbox'], isTrue);
    },
  );

  test(
    'malformed JSON or TOML settings file reports warning and avoids low',
    () {
      write('.claude/settings.json', '{not valid json');
      final claude = reports.agent(adapters['claude']!);
      expect(claude['level'], isNot('low'));
      expect(
        (claude['risks'] as List).map((r) => r['title']),
        contains('Settings file could not be read'),
      );

      write('.codex/config.toml', 'approval_policy = [unterminated');
      final codex = reports.agent(adapters['codex']!);
      expect(codex['level'], 'medium');
      expect(
        (codex['risks'] as List).map((r) => r['title']),
        contains('Settings file could not be read'),
      );

      write('.hermes/config.yaml', 'approvals: [unterminated');
      final hermes = reports.agent(adapters['hermes']!);
      expect(hermes['level'], 'medium');
      expect(
        (hermes['risks'] as List).map((r) => r['title']),
        contains('Settings file could not be read'),
      );
    },
  );

  test('Pi custom defaultTools list with bash is rated high risk', () {
    write(
      '.pi/agent/settings.json',
      jsonEncode({
        'defaultTools': ['read', 'bash', 'edit', 'write'],
      }),
    );
    final pi = reports.agent(adapters['pi']!);
    expect(pi['level'], 'high');
    expect(
      (pi['risks'] as List).map((r) => r['title']),
      contains('Runs commands without asking'),
    );
  });

  test(
    'OpenCode multi-entry map rates high and edits clean conflicting grants',
    () {
      write(
        '.config/opencode/opencode.json',
        jsonEncode({
          'permission': {
            'bash': {'*': 'allow', 'git *': 'allow', 'rm *': 'deny'},
          },
        }),
      );
      final oc = reports.agent(adapters['opencode']!);
      expect(oc['level'], 'high');
      final askPlan = securityPlan(
        oc,
        'opencode',
        'permission.bash',
        'ask',
        config,
      );
      final askNext = jsonDecode(askPlan.changes.single.next) as Map;
      expect(askNext['permission']['bash'], {'*': 'ask', 'rm *': 'deny'});

      final denyPlan = securityPlan(
        oc,
        'opencode',
        'permission.bash',
        'deny',
        config,
      );
      final denyNext = jsonDecode(denyPlan.changes.single.next) as Map;
      expect(denyNext['permission']['bash'], {'*': 'deny', 'rm *': 'deny'});
    },
  );

  test(
    'allow rules catch command(*), interpreter grants, and >200 entries',
    () {
      write(
        '.gemini/antigravity-cli/settings.json',
        jsonEncode({
          'permissions': {
            'allow': ['command(*)'],
          },
        }),
      );
      final agy = reports.agent(adapters['agy']!);
      expect(agy['level'], 'high');
      expect(
        (agy['risks'] as List).map((r) => r['title']),
        contains('Every shell command allowed'),
      );

      write(
        '.claude/settings.json',
        jsonEncode({
          'permissions': {
            'allow': [
              for (var i = 0; i < 205; i++) 'Read(file$i.txt)',
              'Bash(python3:*)',
            ],
          },
        }),
      );
      final claude = reports.agent(adapters['claude']!);
      expect(claude['level'], 'medium');
      expect(
        (claude['risks'] as List).map((r) => r['title']),
        contains('Broad script interpreter allowed'),
      );
    },
  );
}
