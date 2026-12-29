import 'dart:io';

import 'package:maprisma_core/src/features/acp_permissions.dart';
import 'package:maprisma_core/src/features/project_access.dart';
import 'package:test/test.dart';

void main() {
  test('fullAccessArgvFor provides native highest-permission flags', () {
    expect(
      fullAccessArgvFor('claude'),
      contains('--dangerously-skip-permissions'),
    );
    expect(fullAccessArgvFor('codex'), contains('danger-full-access'));
    expect(fullAccessArgvFor('gemini'), contains('yolo'));
    expect(fullAccessArgvFor('copilot'), contains('--allow-all-tools'));
    expect(fullAccessArgvFor('agy'), contains('auto'));
    expect(fullAccessArgvFor('unknown-agent'), isNull);
  });

  test(
    'AcpPermissionBroker Option B: full-unrestricted requires confirmation and still blocks rm -rf /',
    () async {
      final tmp = Directory.systemTemp.createTempSync('maprisma-optb-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final opts = [
        {'kind': 'allow_once', 'optionId': 'ok'},
        {'kind': 'reject_once', 'optionId': 'no'},
      ];

      final unconfirmed = AcpPermissionBroker(
        access: 'full-unrestricted',
        role: 'lead',
        phase: 'running',
        allowPush: true,
        effectiveCwd: tmp.path,
        headless: true,
        fullAccessConfirmed: false,
      );
      final denied = await unconfirmed.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': 'docker compose up -d'},
        },
        'options': opts,
      });
      expect(denied.decision, AcpDecision.deny);

      final confirmed = AcpPermissionBroker(
        access: 'full-unrestricted',
        role: 'lead',
        phase: 'running',
        allowPush: true,
        effectiveCwd: tmp.path,
        headless: true,
        fullAccessConfirmed: true,
      );
      final allowed = await confirmed.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': 'docker compose up -d'},
        },
        'options': opts,
      });
      expect(allowed.decision, AcpDecision.allowOnce);
      expect(allowed.reason, 'full_unrestricted_allowed');

      final catastrophic = await confirmed.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': 'rm -rf /'},
        },
        'options': opts,
      });
      expect(catastrophic.decision, AcpDecision.deny);
      expect(catastrophic.reason, 'command_forbidden');
    },
  );

  test(
    'AcpPermissionBroker rejects safe-command flag bypasses and supports extraPaths',
    () async {
      final tmp = Directory.systemTemp.createTempSync('maprisma-extra-');
      final proj = Directory('${tmp.path}/proj')..createSync();
      final extra = Directory('${tmp.path}/extra')..createSync();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final opts = [
        {'kind': 'allow_once', 'optionId': 'ok'},
        {'kind': 'reject_once', 'optionId': 'no'},
      ];

      final unsandboxed = AcpPermissionBroker(
        access: 'project-autonomous',
        role: 'lead',
        phase: 'running',
        allowPush: false,
        effectiveCwd: proj.path,
        extraPaths: [extra.path],
        escalationPolicy: 'auto_in_project',
        headless: true,
      );
      final blockedUnsandboxed = await unsandboxed.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': './build.sh'},
        },
        'options': opts,
      });
      expect(blockedUnsandboxed.decision, AcpDecision.deny);

      final broker = AcpPermissionBroker(
        access: 'project-autonomous',
        role: 'lead',
        phase: 'running',
        allowPush: false,
        effectiveCwd: proj.path,
        extraPaths: [extra.path],
        escalationPolicy: 'auto_in_project',
        terminalSandboxEnforced: true,
        headless: true,
      );

      final badMake = await broker.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': 'make -f /tmp/evil.mk'},
        },
        'options': opts,
      });
      expect(badMake.decision, AcpDecision.deny);

      final badPip = await broker.evaluate({
        'toolCall': {
          'kind': 'execute',
          'rawInput': {'command': 'python3 -m pip install evil'},
        },
        'options': opts,
      });
      expect(badPip.decision, AcpDecision.deny);

      final extraEdit = await broker.evaluate({
        'toolCall': {
          'kind': 'edit',
          'rawInput': {'path': '${extra.path}/file.dart'},
        },
        'options': opts,
      });
      expect(extraEdit.decision, AcpDecision.allowOnce);
    },
  );

  test('recommendProjectSetup hardware tiers and strict offline filtering', () {
    final rec = recommendProjectSetup(
      'long_job',
      vramGb: 24,
      ramGb: 64,
      gpuName: 'RTX 4090',
      installedAgents: ['codex', 'claude'],
      localServers: ['llamacpp'],
    );
    expect(rec['hardware_tier'], 'local_sweet_spot');
    expect(rec['recommended_access'], 'project-autonomous');
    expect(rec['escalation_policy'], 'auto_in_project');

    final offline = recommendProjectSetup(
      'private_local',
      vramGb: 24,
      ramGb: 64,
      installedAgents: ['claude', 'codex'],
      localServers: ['llamacpp'],
      localAgents: const [],
    );
    expect(offline['suggested_team'], isEmpty);
    expect(agentEnforcement('codex')['kind'], 'os-sandbox');
  });
}
