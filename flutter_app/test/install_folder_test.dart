import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/install_folder.dart';
import 'package:maprisma/installer_review.dart';
import 'package:maprisma/agent_action_dialog.dart';

void main() {
  String tr(String s) => s;
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets(
    'manual agent install offers guidance without terminal or approval',
    (tester) async {
      await tester.pumpWidget(
        host(
          AgentActionReview(
            plan: {
              'name': 'Sample',
              'action': 'install',
              'external': true,
              'commands': [],
              'data': [],
              'url': 'https://example.org',
              'runnable': false,
            },
            tr: tr,
            onConfirm: () => fail('unexpected install'),
            onCancel: () {},
          ),
        ),
      );
      expect(find.text('https://example.org'), findsOneWidget);
      expect(find.textContaining('no automatic installer'), findsOneWidget);
      expect(find.textContaining('separate terminal'), findsNothing);
      expect(find.text('Continue'), findsNothing);
      expect(find.text('Copy command'), findsNothing);
    },
  );

  testWidgets(
    'a cancelled or unchanged selection leaves the review alone and reset requests the default',
    (tester) async {
      final answers = <String?>[null, '/mounted', '/new drive'];
      final changes = <String>[];
      await tester.pumpWidget(
        host(
          InstallFolder(
            root: '/mounted',
            tr: tr,
            onChanged: changes.add,
            pick: () async => answers.removeAt(0),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Choose folder…'));
        await tester.pump();
      }
      expect(changes, ['/new drive']);
      await tester.tap(find.text('Use default folder'));
      expect(changes, ['/new drive', '']);
    },
  );

  testWidgets(
    'a supported install shows resolved paths, a fixed install hides the picker',
    (tester) async {
      for (final supported in [true, false]) {
        await tester.pumpWidget(
          host(
            InstallerReview(
              preview: {
                'folder': '/drive/jan',
                'models': '/drive/jan/models',
                'name': 'Jan',
                'version': '1',
                'build': '',
                if (supported) 'install_folder': '/drive/jan',
              },
              root: '/drive',
              tr: tr,
              choice: InstallerChoice(''),
              onConfirm: () => fail('unexpected install'),
              onCancel: () {},
              onFolder: (_) {},
            ),
          ),
        );
        expect(
          find.byType(InstallFolder),
          supported ? findsOneWidget : findsNothing,
        );
        expect(find.text('/drive/jan/models'), findsOneWidget);
      }
    },
  );

  testWidgets(
    'a mise install shows the shared directory with the reviewed commands',
    (tester) async {
      String? requested;
      await tester.pumpWidget(
        host(
          AgentActionReview(
            plan: {
              'action': 'install',
              'commands': [
                'mise --yes install --shared /drive/mise-installs codex',
              ],
              'name': 'Codex',
              'data': [],
              'runnable': true,
              'install_folder': '/drive/mise-installs',
            },
            root: '/drive',
            tr: tr,
            onFolder: (path) => requested = path,
            onConfirm: () => fail('unexpected install'),
            onCancel: () {},
          ),
        ),
      );
      expect(find.text('/drive/mise-installs'), findsOneWidget);
      await tester.tap(find.text('Use default folder'));
      expect(requested, '');
    },
  );
}
