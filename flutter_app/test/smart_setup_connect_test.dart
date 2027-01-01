import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/backend.dart' show BackendError;
import 'package:maprisma/core_client.g.dart';
import 'package:maprisma/map_smart_card.dart';
import 'package:maprisma/installer_review.dart';

void main() {
  testWidgets('Windows provider review shows the exact package before install', (
    tester,
  ) async {
    const command =
        'winget.exe install --id Ollama.Ollama --exact --source winget --no-upgrade --disable-interactivity';
    var confirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstallerReview(
            preview: const {'name': 'Ollama', 'command': command, 'build': ''},
            choice: InstallerChoice(''),
            tr: (s) => s,
            onConfirm: () => confirmed = true,
            onCancel: () => fail('unexpected cancellation'),
          ),
        ),
      ),
    );
    expect(find.text(command), findsOneWidget);
    expect(find.text('Start at login'), findsNothing);
    expect(find.text('Program folder'), findsNothing);
    expect(confirmed, isFalse);
    await tester.tap(find.text('Install'));
    expect(confirmed, isTrue);
  });

  testWidgets(
    'setup_connect checklist runs reviewed steps and reconciles until done',
    (tester) async {
      final ranSteps = <Map<String, dynamic>>[];
      var reconciledCount = 0;
      var appliedCalled = false;
      var allowStep = false;
      var failPrecheck = false;

      final step1Response = {
        'agent': 'hermes',
        'agent_name': 'Hermes',
        'provider': 'ollama',
        'provider_name': 'Ollama',
        'done': false,
        'summary': 'Next: Install Hermes (and enable add-on)',
        'steps': [
          {
            'id': 'agent_install',
            'kind': 'agent_install',
            'command': 'hermes',
            'enable_addon': 'agent-hermes',
            'title': 'Install Hermes (and enable add-on)',
            'status': 'next',
          },
          {
            'id': 'connect',
            'kind': 'connect_provider',
            'command': 'hermes',
            'item': 'ollama',
            'model': 'qwen3:8b',
            'use_now': true,
            'title': 'Connect Hermes to Ollama',
            'status': 'pending',
          },
        ],
        'next': {
          'id': 'agent_install',
          'kind': 'agent_install',
          'command': 'hermes',
          'enable_addon': 'agent-hermes',
          'title': 'Install Hermes (and enable add-on)',
          'status': 'next',
        },
      };
      final step2Response = {
        'agent': 'hermes',
        'agent_name': 'Hermes',
        'provider': 'ollama',
        'provider_name': 'Ollama',
        'done': false,
        'summary': 'Next: Connect Hermes to Ollama',
        'steps': [
          {
            'id': 'connect',
            'kind': 'connect_provider',
            'command': 'hermes',
            'item': 'ollama',
            'model': 'qwen3:8b',
            'use_now': true,
            'title': 'Connect Hermes to Ollama',
            'status': 'next',
          },
        ],
        'next': {
          'id': 'connect',
          'kind': 'connect_provider',
          'command': 'hermes',
          'item': 'ollama',
          'model': 'qwen3:8b',
          'use_now': true,
          'title': 'Connect Hermes to Ollama',
          'status': 'next',
        },
      };
      final doneResponse = {
        'agent': 'hermes',
        'agent_name': 'Hermes',
        'provider': 'ollama',
        'provider_name': 'Ollama',
        'done': true,
        'summary': 'Hermes is connected to Ollama.',
        'steps': const <Map<String, dynamic>>[],
        'next': null,
      };
      Map<String, Object?> currentState = step1Response;

      final client = CoreClient.fromCall((method, params) async {
        if (method == 'map.smart_ask') {
          return {'task': 'task-1'};
        }
        if (method == 'tasks.status') {
          return {
            'state': 'done',
            'result': {
              'status': 'proposal',
              'summary': 'Set up Hermes and connect it to Ollama.',
              'proposal': 'prop-1',
              'candidates': [
                {
                  'id': 'c1',
                  'kind': 'setup_connect',
                  'title': 'Hermes → Ollama',
                  'steps': step1Response['steps'],
                  'next': step1Response['next'],
                },
              ],
            },
          };
        }
        if (method == 'map.smart_setup_next') {
          reconciledCount++;
          expect(params['proposal'], 'prop-1');
          expect(params['candidate'], 'c1');
          if (failPrecheck) {
            throw BackendError('invalid_request', 'This proposal has expired');
          }
          return currentState;
        }
        return const {};
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MapSmartCard(
                column: 'auto',
                title: 'Ask AI',
                open: true,
                showBar: false,
                onToggle: () {},
                tr: (s) => s,
                client: client,
                helpers: const [
                  {
                    'command': 'claude',
                    'name': 'Claude Code',
                    'local': false,
                    'web_search': true,
                  },
                ],
                onSetupStep: (step) async {
                  ranSteps.add(step);
                  if (!allowStep) return false;
                  currentState = step['id'] == 'agent_install'
                      ? step2Response
                      : doneResponse;
                  return true;
                },
                onApplied: (_) => appliedCalled = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'Install Hermes and connect it to Ollama',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Hermes → Ollama'), findsOneWidget);
      expect(find.text('Install Hermes (and enable add-on)'), findsOneWidget);
      expect(find.text('Connect Hermes to Ollama'), findsOneWidget);

      // Cancelled step runs pre-step validation only and retains the checklist.
      await tester.tap(find.byKey(const ValueKey('smart-setup-run-c1')));
      await tester.pumpAndSettle();
      expect(ranSteps.length, 1);
      expect(reconciledCount, 1);
      expect(find.text('Install Hermes (and enable add-on)'), findsOneWidget);

      // Confirmed first step runs pre-step + post-step map.smart_setup_next.
      allowStep = true;
      await tester.tap(find.byKey(const ValueKey('smart-setup-run-c1')));
      await tester.pumpAndSettle();
      expect(ranSteps.length, 2);
      expect(reconciledCount, 3);
      expect(find.text('Check again'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Install Hermes (and enable add-on)'), findsNothing);
      expect(find.text('Connect Hermes to Ollama'), findsOneWidget);

      // Failed pre-step reconciliation aborts before invoking onSetupStep.
      failPrecheck = true;
      await tester.tap(find.byKey(const ValueKey('smart-setup-run-c1')));
      await tester.pumpAndSettle();
      expect(ranSteps.length, 2);
      expect(reconciledCount, 4);
      expect(find.text('This proposal has expired'), findsOneWidget);

      // Return to checklist and complete second step (pre-step + post-step).
      failPrecheck = false;
      await tester.tap(find.byKey(const ValueKey('smart-back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('smart-setup-run-c1')));
      await tester.pumpAndSettle();
      expect(ranSteps.length, 3);
      expect(reconciledCount, 6);
      expect(appliedCalled, isTrue);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Hermes is connected to Ollama.'), findsOneWidget);
    },
  );

  testWidgets(
    'stale map.smart_setup_next response after leaving proposal is discarded',
    (tester) async {
      final pending = Completer<Map<String, dynamic>>();
      var stepCalled = false;
      final step = {
        'id': 'agent_addon_enable',
        'kind': 'addon_enable',
        'addon': 'agent-hermes',
        'title': 'Enable Hermes add-on',
        'status': 'next',
      };
      final client = CoreClient.fromCall((method, params) async {
        if (method == 'map.smart_ask') return {'task': 'task-1'};
        if (method == 'tasks.status') {
          return {
            'state': 'done',
            'result': {
              'status': 'proposal',
              'summary': 'Enable Hermes add-on.',
              'proposal': 'prop-stale',
              'candidates': [
                {
                  'id': 'c1',
                  'kind': 'setup_connect',
                  'title': 'Hermes → Ollama',
                  'steps': [step],
                  'next': step,
                },
              ],
            },
          };
        }
        if (method == 'map.smart_setup_next') {
          return pending.future;
        }
        return const {};
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MapSmartCard(
                column: 'auto',
                title: 'Ask AI',
                open: true,
                showBar: false,
                onToggle: () {},
                tr: (s) => s,
                client: client,
                helpers: const [
                  {
                    'command': 'claude',
                    'name': 'Claude Code',
                    'local': false,
                    'web_search': true,
                  },
                ],
                onSetupStep: (_) async {
                  stepCalled = true;
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'Install Hermes and connect it to Ollama',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('smart-setup-run-c1')));
      await tester.pump();
      // Leave the proposal while reconciliation is still pending.
      await tester.tap(find.byKey(const ValueKey('smart-back')));
      await tester.pumpAndSettle();

      pending.complete({
        'agent': 'hermes',
        'agent_name': 'Hermes',
        'provider': 'ollama',
        'provider_name': 'Ollama',
        'done': false,
        'summary': 'Next: Enable Hermes add-on',
        'steps': [step],
        'next': step,
      });
      await tester.pumpAndSettle();

      expect(stepCalled, isFalse);
    },
  );

  testWidgets(
    'Ask AI overlay hides while a setup step review runs and reappears afterward',
    (tester) async {
      final reviewGate = Completer<bool>();
      final step = {
        'id': 'agent_addon_enable',
        'kind': 'addon_enable',
        'addon': 'agent-hermes',
        'title': 'Enable Hermes add-on',
        'status': 'next',
      };
      final client = CoreClient.fromCall((method, params) async {
        if (method == 'map.smart_ask') return {'task': 'task-1'};
        if (method == 'tasks.status') {
          return {
            'state': 'done',
            'result': {
              'status': 'proposal',
              'summary': 'Enable Hermes add-on.',
              'proposal': 'prop-hide',
              'candidates': [
                {
                  'id': 'c1',
                  'kind': 'setup_connect',
                  'title': 'Hermes → Ollama',
                  'steps': [step],
                  'next': step,
                },
              ],
            },
          };
        }
        if (method == 'map.smart_setup_next') {
          return {
            'agent': 'hermes',
            'agent_name': 'Hermes',
            'provider': 'ollama',
            'provider_name': 'Ollama',
            'done': false,
            'summary': 'Next: Enable Hermes add-on',
            'steps': [step],
            'next': step,
          };
        }
        return const {};
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MapSmartCard(
                column: 'auto',
                title: 'Ask AI',
                open: true,
                showBar: false,
                onToggle: () {},
                tr: (s) => s,
                client: client,
                helpers: const [
                  {
                    'command': 'claude',
                    'name': 'Claude Code',
                    'local': false,
                    'web_search': true,
                  },
                ],
                onSetupStep: (_) => reviewGate.future,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'Install Hermes and connect it to Ollama',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('smart-card')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('smart-setup-run-c1')));
      await tester.pump();

      // Overlay is hidden while onSetupStep presents the app's review dialog.
      expect(find.byKey(const ValueKey('smart-card')), findsNothing);

      reviewGate.complete(false);
      await tester.pumpAndSettle();

      // Overlay returns directly to the checklist when review completes.
      expect(find.byKey(const ValueKey('smart-card')), findsOneWidget);
      expect(find.text('Enable Hermes add-on'), findsOneWidget);
    },
  );

  testWidgets(
    'suspendOverlay keeps proposal hidden until terminal closes, then reconciles',
    (tester) async {
      final suspended = ValueNotifier<bool>(false);
      var setupNextCalls = 0;
      var done = false;
      final step = {
        'id': 'agent_install',
        'kind': 'agent_install',
        'command': 'hermes',
        'title': 'Install Hermes',
        'status': 'next',
      };
      final client = CoreClient.fromCall((method, params) async {
        if (method == 'map.smart_ask') return {'task': 'task-1'};
        if (method == 'tasks.status') {
          return {
            'state': 'done',
            'result': {
              'status': 'proposal',
              'summary': 'Install Hermes.',
              'proposal': 'prop-suspend',
              'candidates': [
                {
                  'id': 'c1',
                  'kind': 'setup_connect',
                  'title': 'Hermes → Ollama',
                  'steps': [step],
                  'next': step,
                },
              ],
            },
          };
        }
        if (method == 'map.smart_setup_next') {
          setupNextCalls++;
          if (done) {
            return {
              'agent': 'hermes',
              'agent_name': 'Hermes',
              'provider': 'ollama',
              'provider_name': 'Ollama',
              'done': true,
              'summary': 'Hermes is connected to Ollama.',
              'steps': const <Map<String, dynamic>>[],
              'next': null,
            };
          }
          return {
            'agent': 'hermes',
            'agent_name': 'Hermes',
            'provider': 'ollama',
            'provider_name': 'Ollama',
            'done': false,
            'summary': 'Next: Install Hermes',
            'steps': [step],
            'next': step,
          };
        }
        return const {};
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: suspended,
                builder: (_, isSuspended, _) => MapSmartCard(
                  column: 'auto',
                  title: 'Ask AI',
                  open: true,
                  showBar: false,
                  suspendOverlay: isSuspended,
                  onToggle: () {},
                  tr: (s) => s,
                  client: client,
                  helpers: const [
                    {
                      'command': 'claude',
                      'name': 'Claude Code',
                      'local': false,
                      'web_search': true,
                    },
                  ],
                  onSetupStep: (_) async {
                    suspended.value = true;
                    return true;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'Install Hermes and connect it to Ollama',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('smart-setup-run-c1')));
      await tester.pumpAndSettle();

      // Terminal is open: Ask AI stays suspended above it.
      expect(find.byKey(const ValueKey('smart-card')), findsNothing);
      final callsBeforeResume = setupNextCalls;

      // Closing the terminal restores Ask AI and triggers reconciliation.
      done = true;
      suspended.value = false;
      await tester.pumpAndSettle();

      expect(setupNextCalls, greaterThan(callsBeforeResume));
      expect(find.byKey(const ValueKey('smart-card')), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);

      // Undoing the final connection while suspended reconciles back off Done.
      final callsBeforeUndo = setupNextCalls;
      suspended.value = true;
      await tester.pumpAndSettle();
      done = false;
      suspended.value = false;
      await tester.pumpAndSettle();

      expect(setupNextCalls, greaterThan(callsBeforeUndo));
      expect(find.text('Done'), findsNothing);
      expect(find.text('Install Hermes'), findsOneWidget);
    },
  );
}
