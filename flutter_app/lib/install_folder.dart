import 'package:material_ui/material_ui.dart';
import 'folder_picker.dart';

/// A selection requests another review. It never confirms an install.
class InstallFolder extends StatelessWidget {
  const InstallFolder({
    super.key,
    required this.root,
    required this.tr,
    required this.onChanged,
    this.pick,
  });

  final String root;
  final String Function(String) tr;
  final ValueChanged<String> onChanged;
  final Future<String?> Function()? pick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr(
          'Choose a parent folder. Review the new location before installing.',
        ),
      ),
      Wrap(
        children: [
          TextButton.icon(
            icon: const Icon(Icons.folder_open),
            label: Text(tr('Choose folder…')),
            onPressed: () async {
              final next =
                  await (pick?.call() ??
                      chooseFolder(
                        title: tr('Choose folder'),
                        initialDirectory: root.isEmpty ? null : root,
                      ));
              if (context.mounted &&
                  next != null &&
                  next.isNotEmpty &&
                  next != root) {
                onChanged(next);
              }
            },
          ),
          if (root.isNotEmpty)
            TextButton(
              onPressed: () => onChanged(''),
              child: Text(tr('Use default folder')),
            ),
        ],
      ),
    ],
  );
}
