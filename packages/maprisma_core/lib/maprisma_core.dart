import 'src/mcp_catalog.dart' show catalogPicks;
import 'src/installers.dart' show Installers;

export 'src/core.dart';
export 'src/provider_config.dart' show configInt, configModel;
export 'src/addons.dart' show maprismaVersion;
export 'src/desktop.dart';
export 'src/windows_install.dart' show windowsInstallAvailable;
export 'src/identity.dart';
export 'src/posix_ffi.dart';
export 'src/features/portable_posix.dart' show PortablePosix;
export 'src/windows_config.dart' show pinWindowsScreenshotFolder;
export 'src/install_presence.dart';
export 'src/protocol.dart';
export 'src/service_i18n.dart';
export 'src/settings.dart';
export 'src/core_tasks.dart'
    show
        coreHandle,
        handleRoutes,
        corePreviewKinds,
        corePreview,
        coreMapEdits,
        coreFirstRoutes,
        coreProviderRun;
export 'src/clipboard.dart' show boundedClipboardText, maxTerminalPaste;
export 'src/report_format.dart' show formatTopicReport;
export 'src/smart_card.dart' show smartSource;

/// The map can list a missing provider before the provider page is open.
/// An add-on's installer capability alone does not guarantee a usable recipe.
bool runtimeInstallAvailable(String key) => Installers.canInstallRuntime(key);

/// Offline copy for discovery. Launch specifications stay behind mcp.catalog.
final recommendedTools = [
  for (final pick in catalogPicks)
    (
      key: pick['key'] as String,
      title: pick['title'] as String,
      maker: pick['maker'] as String,
      about: pick['about'] as String,
      examples: List<String>.unmodifiable(pick['tries'] as List),
      needs: pick['needs'] as String,
    ),
];
