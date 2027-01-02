import 'mcp_tools_view.dart';
import 'setup_view.dart';
import 'online_agent_setup.dart';
import 'comparison_review.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'package:maprisma_core/maprisma_core.dart'
    show
        InstanceLockState,
        runtimeInstallAvailable,
        windowsInstallAvailable,
        maprismaVersion,
        takeInstanceLock,
        writeLaunchRecord;
import 'package:maprisma_ui/errors.dart' show installMaprismaErrorHandlers;
import 'package:maprisma_ui/settings.dart' show TrayStrings, WindowsTrayClient;
import 'package:maprisma_ui/update.dart';

import 'backend.dart';
import 'linux_window_binding.dart';
import 'map_benchmark.dart';
import 'map_snapshot.dart';
import 'task_card.dart';
import 'terminal_tabs.dart';
import 'agent_terminal.dart';
import 'agent_map.dart';
import 'agent_list_view.dart';
import 'agent_details_view.dart';
import 'launch_dialogs.dart';
import 'agent_usage.dart';
import 'usage_sweep.dart';
import 'cost_card.dart';
import 'settings_view.dart';
import 'reports_page.dart';
import 'ai_project_center.dart';
import 'main_tabs.dart';
import 'features.dart';
import 'history_import_controller.dart';
import 'app_theme.dart';
import 'map_zoom.dart';
import 'test_shots.dart';
import 'window_popup.dart';
import 'project_start_menu.dart';
import 'addon_details.dart';
import 'map_legend.dart';
import 'map_groups.dart';
import 'map_welcome.dart';
import 'map_addons_focus.dart';
import 'first_agent_view.dart';
import 'first_agent_controller.dart';
import 'installer_review.dart';
import 'agent_security_view.dart';
import 'api_key_review.dart';
import 'performance_view.dart';
import 'interrupted_jobs.dart';
import 'found_on_pc_view.dart';
import 'help_view.dart';
import 'overlay_window.dart';
import 'item_details_view.dart';
import 'map_layout.dart' show withAgentLinks;
import 'map_editor.dart' show mapColumnLayers;
import 'action_rules_window.dart';
import 'map_smart_card.dart'
    show
        MapSmartCard,
        SmartStatusData,
        SmartStatusIcon,
        mapSmartColumns,
        smartHelperChosen,
        smartOpenRules,
        smartWindowsShown;
import 'agent_activity_dialog.dart';
import 'agent_action_dialog.dart';
import 'providers_view.dart';
import 'provider_task_dialog.dart';
import 'connections_view.dart';
import 'discover_view.dart';
import 'context_review.dart';
import 'model_removal_dialog.dart';
import 'subagents_dialog.dart';
import 'package:maprisma_ui/window_style.dart';
import 'window_size.dart';
import 'skin.dart';

part 'live_agents.dart';

/// When the background tuning (task 029) first looks after the start, and
/// how often it tries again while the core is busy with other tasks; tests
/// shorten them.
@visibleForTesting
Duration tuneDelay = const Duration(seconds: 30);
@visibleForTesting
int tuneTries = 5;

void main(List<String> args) async {
  if (args.isNotEmpty && args.first.startsWith('--map-benchmark')) {
    final options = MapBenchmarkOptions.parse(args);
    WidgetsFlutterBinding.ensureInitialized();
    await windowManager.ensureInitialized();
    await windowManager.setSize(const Size(1600, 1400));
    runApp(MapBenchmark(options: options));
    return;
  }
  final linuxBinding = Platform.isLinux ? LinuxWindowBinding() : null;
  WidgetsFlutterBinding.ensureInitialized();
  installMaprismaErrorHandlers(appId: 'maprisma');
  await windowManager.ensureInitialized();
  // Task 073: the release installer replaces this bundle only while no Maprisma of it runs.
  final bundle = File(Platform.resolvedExecutable).parent.path;
  if (takeInstanceLock(bundle) == InstanceLockState.busy) {
    await windowManager.setSize(const Size(520, 200));
    runApp(const InstallBusyApp());
    return;
  }
  // How Maprisma Control can start this Maprisma again (an AppImage, an /opt install).
  writeLaunchRecord(Platform.environment, Platform.resolvedExecutable);
  await windowManager.setPreventClose(true);
  // The size the user gave the window last time (window.json).
  final sizes = WindowSizeStore(windowSizePath(Platform.environment));
  final size = sizes.load();
  if (size != null) await windowManager.setSize(size);
  runApp(
    MaprismaApp(
      finishLinuxFrame: linuxBinding?.finishFrame,
      windowSizes: sizes,
      followWindowStyle: true,
      startUpdater: true,
    ),
  );
}

/// Shown instead of Maprisma while its install is being replaced or removed (task 073). The core is
/// not started yet, so the text comes from here, in the 8 languages of translations/.
class InstallBusyApp extends StatelessWidget {
  const InstallBusyApp({super.key});

  static const texts = {
    'en': 'Maprisma is being installed or removed. Start it again in a moment.',
    'de':
        'Maprisma wird gerade installiert oder entfernt. Starte es gleich noch einmal.',
    'fr':
        'Maprisma est en cours d’installation ou de suppression. Relancez-le dans un instant.',
    'es':
        'Maprisma se está instalando o eliminando. Vuelve a iniciarlo en un momento.',
    'it':
        'Maprisma è in fase di installazione o rimozione. Riavvialo tra un momento.',
    'pt':
        'O Maprisma está a ser instalado ou removido. Inicie-o de novo daqui a pouco.',
    'nl': 'Maprisma wordt geïnstalleerd of verwijderd. Start het zo opnieuw.',
    'pl':
        'Maprisma jest właśnie instalowana lub usuwana. Uruchom ją ponownie za chwilę.',
  };

  static String text(String locale) =>
      texts[locale.split(RegExp('[_.-]')).first] ?? texts['en']!;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              text(Platform.localeName),
              key: const ValueKey('install-busy'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => exit(0), child: const Text('OK')),
          ],
        ),
      ),
    ),
  );
}

class MaprismaApp extends StatefulWidget {
  const MaprismaApp({
    super.key,
    this.finishLinuxFrame,
    this.connectBackend,
    this.supportsModelTuning,
    this.windowShots,
    this.windowSizes,
    this.followWindowStyle = false,
    this.updater,
    this.startUpdater = false,
  });

  /// App windows (~/.config/maprisma/windows.json, chosen in Maprisma
  /// Settings): main() follows it; tests leave it out and stay solid.
  final bool followWindowStyle;

  /// Linux waits for the last frames before GTK tears down its renderer.
  final Future<void> Function()? finishLinuxFrame;

  /// Remembers the window's size after a resize; tests leave it out.
  final WindowSizeStore? windowSizes;

  /// Allows isolated service fixtures; production always starts its bundled service.
  final Future<Backend> Function()? connectBackend;

  /// Fixture backends can simulate the Linux measurement service.
  final bool? supportsModelTuning;

  /// Tests keep their pictures away from the user's folder.
  final WindowShots? windowShots;

  /// Injectable self-update controller (tests pass a fake [Updater]).
  final Updater? updater;

  /// Starts scheduled update checks on mount (false by default so widget tests
  /// never leak timers or perform network requests).
  final bool startUpdater;

  @override
  State<MaprismaApp> createState() => _MaprismaAppState();
}

class _MaprismaAppState extends State<MaprismaApp> with WindowListener {
  bool get _supportsModelTuning =>
      widget.supportsModelTuning ?? Platform.isLinux;

  final _navigator = GlobalKey<NavigatorState>();

  /// F12: a picture of this window and a note (test_shots.dart). In a recorded
  /// test both go next to the protocol.
  final _shots = TestShots.fromEnvironment(Platform.environment);
  late final _windowShots =
      widget.windowShots ?? WindowShots.fromEnvironment(Platform.environment);
  final _shotArea = GlobalKey();
  bool _shooting = false;

  bool _helperLoaded = false;

  /// Something changed while the map was out of sight.
  bool _mapStale = false;

  /// Only after the saved choice was read; a save never disturbs the map.
  void _smartHelperChanged() {
    _sessionHelper = null;
    if (!_helperLoaded) return;
    final client = _maybeClient;
    if (client == null) return;
    unawaited(
      client
          .settingsUpdate(values: {'smart_helper': smartHelperChosen.value})
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  void _smartWindowsChanged() {
    if (mounted) setState(() {});
  }

  bool _shotKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.f12) {
      return false;
    }
    // F12 alone: Ctrl, Shift, Alt or Super with it belong to someone else.
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed ||
        keys.isShiftPressed ||
        keys.isAltPressed ||
        keys.isMetaPressed) {
      return false;
    }
    if (_shots == null) {
      final on = (_snapshot?['settings'] as Map?)?['screenshot_key'] != false;
      // A program in a terminal may use F12 itself.
      if (!on || _visibleTerminal != null) return false;
    }
    unawaited(_takeShot());
    return true;
  }

  static String _shotError(Object error) => switch (error) {
    FileSystemException(:final osError?) when osError.message.isNotEmpty =>
      osError.message,
    FileSystemException(:final osError?) =>
      '${error.message} (errno ${osError.errorCode})',
    FileSystemException(:final message) => message,
    _ => '$error',
  };

  Future<void> _takeShot() async {
    final shots = _shots, context = _navigator.currentContext;
    final area = _shotArea.currentContext?.findRenderObject();
    if (context == null || _shooting) return;
    if (area is! RenderRepaintBoundary) return;
    _shooting = true;
    try {
      final time = DateTime.now();
      final ratio = MediaQuery.devicePixelRatioOf(context);
      final image = await area.toImage(pixelRatio: ratio);
      final ByteData? data;
      try {
        data = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (data == null) return;
      final png = data.buffer.asUint8List();
      final folder = (_snapshot?['settings'] as Map?)?['screenshot_folder'];
      final String path;
      try {
        path =
            await (shots?.save(png, time) ??
                _windowShots.saveTo(folder as String?, png, time));
      } catch (error) {
        _mapNote(
          tr(
            'The screenshot could not be saved: {0}',
          ).replaceAll('{0}', _shotError(error)),
        );
        return;
      }
      if (!context.mounted) return;
      // F12 again while the note is asked for opens no second dialog.
      final note = await showDialog<String>(
        context: context,
        builder: (_) => _ShotNote(path, tr),
      );
      try {
        if (shots != null) {
          await shots.record(path, note ?? '', time);
        } else {
          await _windowShots.note(path, note ?? '');
        }
      } catch (error) {
        _mapNote(
          tr(
            'The note could not be saved: {0}',
          ).replaceAll('{0}', _shotError(error)),
        );
      }
    } catch (_) {
      // A picture must never disturb the app.
    } finally {
      _shooting = false;
    }
  }

  final _terminals = <AgentTerminal>[];
  final _startMenu = ProjectStartMenuController();
  AgentTerminal? _visibleTerminal;
  final _terminalKeys = FocusNode();
  bool _closing = false;

  /// The window page's own focus (its keys: Esc, Ctrl+1 / Ctrl+2).
  final _pageFocus = FocusNode(debugLabel: 'window page', skipTraversal: true);
  int _reviewDepth = 0;
  Backend? _backend;
  CoreClient get _client => CoreClient(_backend!);
  CoreClient? get _maybeClient =>
      _backend == null ? null : CoreClient(_backend!);
  Map<String, dynamic>? _snapshot;
  Map<String, String> _strings = {};
  String? _selected;
  bool _busy = true;
  bool _failed = false;
  Locale? _locale;
  String _search = '';
  bool _showMap = true;
  bool _systemRefreshing = false;
  Map<String, dynamic> _system = {
    'nodes': [],
    'edges': [],
    'notes': [],
    'helpers': [],
    'limited': false,
  };
  final _aiTransform = TransformationController();
  Map<String, dynamic>? _graph;
  Map<String, dynamic>? _agentInfo;
  bool _showSettings = false;
  String? _settingsSection;
  late final Updater _updater;
  late final bool _ownsUpdater;
  int? _focusCategory;
  bool _welcome = false;
  bool _skipWelcomeSearch = false;
  bool _detectionComplete = false;
  late final _guide = FirstAgentController(
    read: _readGuide,
    abandonRead: _abandonGuideRead,
    saveChoice: (route) async {
      final result = await _client.guideChoose(route: route);
      if (result['ok'] != true) throw StateError('Guide choice not saved');
    },
  );
  bool _setupDetecting = false;
  bool _showSetupProgress = false;
  bool _enablingDetected = false;
  bool _setupDetectionFailed = false;
  int _setupRevision = 0;
  Set<String> _setupDetected = {};

  /// Add-ons switched on in this session: their boxes show even in a card
  /// set to only what is connected.
  final Set<String> _switchedOn = {};
  bool _startupChecked = false;
  List<Map<String, dynamic>> _addons = [];
  List<Map<String, dynamic>>? _addonEntries;
  List<Map<String, dynamic>> _smartHelpers = const [];
  bool _taskActive = false;
  Map<String, dynamic> _providers = {'local': [], 'online': []};
  Map<String, dynamic> _connections = {'agents': [], 'mcp': [], 'skills': []};
  String? _connectionUndo;
  String? _moveUndo;
  String? _aiFocus;

  /// Show on map (task 091): the box to pan to once, and the timer that
  /// takes its mark away again.
  String? _mapReveal;
  Timer? _focusTimer;

  /// The Projects board's agent chip (from "Used in N projects"); it lives
  /// with the Projects page and goes with it.
  ({String command, String name})? _projectAgent;
  final _mapSelection = <String>{};
  Timer? _liveTimer;
  Map<String, dynamic>? _mapLayoutOverride;
  Timer? _mapLayoutTimer;
  void _saveMapLayout(Map<String, dynamic> value) {
    _mapLayoutOverride = value;
    _mapLayoutTimer?.cancel();
    _mapLayoutTimer = Timer(const Duration(milliseconds: 300), () async {
      try {
        await _maybeClient?.settingsUpdate(
          values: {'flutter_map_layout': value},
        );
      } catch (_) {
        if (mounted) _actionFailed();
      }
    });
  }

  bool _livePending = false;
  bool _windowFocused = true;
  DateTime? _nextMapScan;

  TaskCardSpec? _card;
  final _viewBodyKeys = <String, GlobalKey>{};
  VoidCallback? _cancelReview;
  bool _reconnecting = false;
  String? _activeView;
  String? get _view => _activeView;
  set _view(String? value) {
    if (value != 'connections') _connectionsOpen = null;
    _activeView = value;
  }

  final _reportsKey = GlobalKey<ReportsPageState>();
  final _projectCenterKey = GlobalKey<AiProjectCenterPageState>();
  Map<String, dynamic> _projectSummary = {'connected': false};
  bool _projectSummaryPending = false;

  /// The main tab (task 086): decided once at the start, then the user's.
  MainTab _mainTab = MainTab.map;
  bool _tabDecided = false;

  /// One departure at a time: a second Esc, Ctrl+2 or click while the save
  /// question is open does nothing.
  bool _departing = false;

  /// The next Project Center `list` asks the host to grow its discovery
  /// generation (Refresh, F5, the window focused again).
  bool _projectRefresh = false;

  /// The Projects tab with nothing over it.
  bool get _showProjectCenter =>
      _mainTab == MainTab.projects &&
      _view == null &&
      !_showSettings &&
      _browser == null &&
      _showMap &&
      _focusCategory == null;

  bool _helpOpening = false;

  /// The Projects page's focus scope, and the node that had the keyboard when
  /// a page covered it: given back when the page shows again.
  final _projectsScope = FocusScopeNode(debugLabel: 'projects page');
  FocusNode? _projectFocus;
  bool _projectsWereShown = false;

  /// The page on screen and able to take the keyboard (no card such as Help,
  /// no terminal over it).
  bool get _projectsFocusable =>
      _showProjectCenter &&
      !_askOpen &&
      _card == null &&
      _visibleTerminal == null;

  /// The shell or the Projects page in the middle of something (a departure,
  /// a step, one of the page's questions): says to wait during a step, and
  /// nothing under a question.
  bool _pageOccupied() {
    final page = _projectCenterKey.currentState;
    final busy = page?.busy ?? false;
    if (!_departing && !busy && !(page?.leaving ?? false)) return false;
    if (busy && !(page?.confirming ?? false)) _waitForStep();
    return true;
  }

  /// From an open project back to its board (Esc, the breadcrumb, the
  /// Projects tab), with the same guards as every departure: not while
  /// closing or another departure, a step or a page question is under way;
  /// a cancelled one gives the keyboard back.
  Future<bool> _backToBoard() async {
    final page = _projectCenterKey.currentState;
    if (page == null || !page.projectOpen) return true;
    if (_closing || _pageOccupied()) return false;
    final keyboard = _projectKeyboard();
    _departing = true;
    try {
      final back = await page.backToBoard();
      if (!back && mounted) _giveBackFocus(keyboard);
      return back;
    } finally {
      _departing = false;
    }
  }

  /// The node in the Projects page that has (or last had) the keyboard.
  FocusNode? _projectKeyboard() {
    final focus = FocusManager.instance.primaryFocus;
    return focus != null && focus.ancestors.contains(_projectsScope)
        ? focus
        : _projectsScope.focusedChild;
  }

  /// A departure that did not happen: the field gets the keyboard back.
  void _giveBackFocus(FocusNode? node) {
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _projectsFocusable &&
          node.context != null &&
          node.ancestors.contains(_projectsScope)) {
        node.requestFocus();
      }
    });
  }

  void _restoreProjectFocus() {
    if (_mainTab != MainTab.projects) _projectFocus = null;
    final shown = _projectsFocusable;
    if (shown && !_projectsWereShown) {
      final node = _projectFocus;
      _projectFocus = null;
      if (node != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _projectsFocusable &&
              node.context != null &&
              node.ancestors.contains(_projectsScope)) {
            node.requestFocus();
          }
        });
      }
    }
    _projectsWereShown = shown;
  }

  /// The tab chosen last, as saved in `main_tab` (null: never chosen).
  MainTab? _savedTab;

  void _saveTab(MainTab tab) {
    if (_savedTab == tab) return;
    _savedTab = tab;
    unawaited(
      _client
          .settingsUpdate(values: {'main_tab': tab.code})
          .then((_) {}, onError: (_) {}),
    );
  }

  /// A page over the Projects tab that leads to the map's own content (Help's
  /// Agents, a group page from the guide): the AI Map tab follows, and the
  /// map is scanned if the start on Projects deferred it.
  void _followMapDestination() {
    if (_mainTab != MainTab.projects || !_tabDecided) return;
    if (_showMap && _focusCategory == null) return;
    _mainTab = MainTab.map;
    _projectAgent = null;
    // The map's first scan, deferred by a start on Projects, runs as soon as
    // the map is on screen (also with scans set to manual).
    if (_graph == null) _mapStale = true;
  }

  Future<void> _refreshProjectSummary() async {
    if (_projectSummaryPending ||
        _closing ||
        !(_backend?.isConnected ?? false)) {
      return;
    }
    _projectSummaryPending = true;
    try {
      final summary = await _client.featuresSummary();
      if (mounted && !sameMapJson(summary, _projectSummary)) {
        setState(() => _projectSummary = summary);
        _notifyLive();
      }
    } catch (_) {
      // Keep the last counts: closing still asks before stopping agents
      // that were running when the summary was last read.
      if (mounted && _projectSummary['connected'] != false) {
        setState(
          () => _projectSummary = {..._projectSummary, 'connected': false},
        );
      }
    } finally {
      _projectSummaryPending = false;
    }
  }

  /// A tab chosen by the user (click, Ctrl+1 / Ctrl+2): every page over the
  /// tabs closes, an open project with unsaved changes asks first, and the
  /// choice is remembered for the next start.
  Future<void> _selectTab(MainTab tab) async {
    if (_keysBlocked || _snapshot == null) return;
    if (_departing || _closing) {
      if (_projectCenterKey.currentState?.busy ?? false) _waitForStep();
      return;
    }
    if (tab == MainTab.map && _mainTab == MainTab.projects) {
      if (!await _leaveProjects()) return;
    }
    // Projects again while a project is open: back to its board.
    final page = _projectCenterKey.currentState;
    if (tab == MainTab.projects &&
        _showProjectCenter &&
        (page?.projectOpen ?? false)) {
      if (await _backToBoard()) _saveTab(tab);
      return;
    }
    if (!await _leaveReports() || !mounted) return;
    // Chosen here: no later page returns to the guide.
    _guideReturn = false;
    setState(() {
      _card = null;
      _browser = null;
      _showSettings = false;
      _showMap = true;
      _showGuide = false;
      _showProviders = false;
      _showConnections = false;
      _focusCategory = null;
      _visibleTerminal = null;
      _askOpen = false;
      _mainTab = tab;
      _inspected = null;
      _inspection++;
      if (tab == MainTab.map) _projectAgent = null;
      if (tab == MainTab.projects) _forgetMapMark();
    });
    _returnToQuestion = false;
    // Every explicit choice counts, also of the tab already shown.
    _saveTab(tab);
    if (tab == MainTab.map) unawaited(_refresh());
  }

  /// Leaving the open project for another page or the AI Map: its
  /// unsaved changes ask Save / Discard / Cancel; while it saves, starts or
  /// pauses, leaving waits. The page itself stays (its return point).
  Future<bool> _leaveProjects() async {
    // Closing asks its own questions; nothing else leaves meanwhile.
    if (_departing || _closing) {
      if (_projectCenterKey.currentState?.busy ?? false) _waitForStep();
      return false;
    }
    if (!_showProjectCenter) return true;
    final page = _projectCenterKey.currentState;
    if (page == null) return true;
    if (page.busy || page.leaving) {
      // Under one of its own questions (also its save question) the
      // question speaks for itself and keeps the keyboard.
      if (page.busy && !page.confirming) _waitForStep();
      return false;
    }
    // Where the keyboard was, for the way back: read before the save
    // question (it and a save move the focus away).
    final keyboard = _projectKeyboard();
    _departing = true;
    try {
      final commit = await page.prepareLeave();
      if (!mounted) return false;
      if (commit == null) {
        // Cancelled or a failed save: the page stays, with its keyboard.
        _giveBackFocus(keyboard);
        return false;
      }
      commit();
      _projectFocus = keyboard;
      return true;
    } finally {
      _departing = false;
    }
  }

  void _waitForStep() {
    final context = _navigator.currentContext;
    if (context == null) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(tr('Wait for the current step'))));
  }

  /// The open project, then Reports: what any header action leaves first.
  Future<bool> _leavePages() async =>
      await _leaveProjects() && await _leaveReports();

  /// Map actions and the problems list work on the map: from Projects they
  /// switch to the AI Map first (through the guard).
  /// Every check first (the open project, then Reports); the tab changes
  /// only once both agreed, so a cancelled departure keeps the return point.
  Future<bool> _toMapFirst() async {
    if (!await _leavePages() || !mounted) return false;
    if (_mainTab == MainTab.map) return true;
    setState(() {
      _mainTab = MainTab.map;
      _projectAgent = null;
    });
    _saveTab(MainTab.map);
    return true;
  }

  /// Show on map from a project's team member: through the guards to the AI
  /// Map, which pans the agent's box into view and marks it for a while.
  /// Temporary: nothing about the layout, pins or view is saved.
  Future<void> _showOnMap(String command) => _revealOnMap('agent:$command');

  /// Show on map or Fix on map (task 092) for any box id: an agent, a local
  /// runtime or a model.
  Future<void> _revealOnMap(String id) async {
    if (_keysBlocked || _snapshot == null) return;
    if (!await _toMapFirst() || !mounted) return;
    _guideReturn = false;
    _focusTimer?.cancel();
    setState(() {
      _card = null;
      _browser = null;
      _showSettings = false;
      _showMap = true;
      _showGuide = false;
      _showProviders = false;
      _showConnections = false;
      _focusCategory = null;
      _visibleTerminal = null;
      _askOpen = false;
      _aiFocus = id;
      // The box is revealed once the map was read (an agent added meanwhile
      // is then on it; a map not read yet gets its first scan here).
      _mapReveal = null;
    });
    _revealWanted = id;
    try {
      await _refresh(refreshMap: true);
    } finally {
      if (mounted && _revealWanted == id) {
        // Only onto the map still shown and freshly read; otherwise
        // nothing waits for later (no stray pan, no lasting mark).
        setState(
          () =>
              _mapOnScreen &&
                  _focusCategory == null &&
                  _browser == null &&
                  !_showProviders &&
                  !_showConnections &&
                  !_failed
              ? _mapReveal = id
              : _forgetMapMark(),
        );
      }
    }
  }

  /// The agent box a Show on map is still on its way to (null: none).
  String? _revealWanted;

  /// Leaving the AI Map: a reveal not done yet and the mark go with it.
  void _forgetMapMark() {
    _focusTimer?.cancel();
    _revealWanted = null;
    _mapReveal = null;
    _aiFocus = null;
  }

  /// The map's answer to [_mapReveal]: the mark stays a few seconds; an agent
  /// that is not on the map (removed, or its layer hidden) says so.
  void _mapRevealed(bool found) {
    if (!mounted) return;
    final id = _mapReveal;
    _revealWanted = null;
    setState(() {
      _mapReveal = null;
      if (!found) _aiFocus = null;
    });
    if (!found) {
      final context = _navigator.currentContext;
      if (context == null) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              tr(
                (id ?? '').startsWith('agent:')
                    ? 'This agent is not on the map.'
                    : 'This is not on the map.',
              ),
            ),
          ),
        );
      return;
    }
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _aiFocus == id) setState(() => _aiFocus = null);
    });
  }

  /// "Used in N projects" on an agent box: the Projects tab with that
  /// agent's chip on the board.
  Future<void> _projectsForAgent(String command) async {
    if (_keysBlocked || _snapshot == null || _departing || _closing) return;
    if (!await _leaveReports() || !mounted) return;
    final node = [
      for (final n in _graph?['nodes'] as List? ?? const [])
        if (n is Map && n['id'] == 'agent:$command') n,
    ].firstOrNull;
    final name = node == null ? command : tr('${node['label']}');
    _guideReturn = false;
    setState(() {
      _card = null;
      _browser = null;
      _showSettings = false;
      _showMap = true;
      _showGuide = false;
      _showProviders = false;
      _showConnections = false;
      _focusCategory = null;
      _visibleTerminal = null;
      _askOpen = false;
      _mainTab = MainTab.projects;
      _projectAgent = (command: command, name: name);
      _forgetMapMark();
    });
    _saveTab(MainTab.projects);
  }

  /// After a switch to the map: its first scan if the start deferred it.
  void _scanIfDeferred() {
    if (_graph == null && mounted) _mapStale = true;
  }

  final _historyImport = HistoryImportController();
  int _reportsTab = 0;
  bool get _showReports => _view == 'reports';

  void _openReports({bool log = false}) async {
    if (!await _leaveProjects()) return;
    if (_showReports && !log) return;
    setState(() {
      _card = null;
      _browser = null;
      _showSettings = false;
      _showMap = true;
      _showGuide = false;
      _focusCategory = null;
      _guideReturn = false;
      _visibleTerminal = null;
      _askOpen = false;
      if (log) _reportsTab = 0;
      _view = 'reports';
    });
    unawaited(_loadHelpers());
  }

  Future<bool> _leaveReports() async {
    if (!_showReports) return true;
    final state = _reportsKey.currentState;
    if (state != null && !await state.allowExit()) return false;
    if (!mounted) return false;
    setState(() => _view = null);
    return true;
  }

  String? _connectionCommand;
  Map<String, dynamic>? _browser;
  Map<String, dynamic>? _browserHardware;

  void _browseModels(Map<String, dynamic> runtime) {
    setState(() {
      _browser = runtime;
      _browserHardware = null;
      _askOpen = false;
    });
    unawaited(_readCapacity(runtime));
  }

  Future<void> _readCapacity(Map<String, dynamic> runtime) async {
    try {
      final result = await _client.modelsHardware();
      if (mounted && identical(runtime, _browser)) {
        setState(
          () => _browserHardware = (result['hardware'] as Map?)
              ?.cast<String, dynamic>(),
        );
      }
    } catch (_) {
      // File listings also carry capacity. Browsing works without either read.
    }
  }

  void _askAboutModel(String prompt) {
    if (_busy) return;
    setState(() {
      _askColumn = 'models';
      _askInitialPrompt = "${tr('Models')}: $prompt";
      _askPromptSeq++;
      _askOpen = true;
    });
    unawaited(_checkAskHelpers());
  }

  bool get _showGuide => _view == 'guide';
  set _showGuide(bool value) {
    if (value) {
      if (_taskActive) return;
      _card = null;
      _browser = null;
      _view = 'guide';
    } else if (_showGuide) {
      _view = null;
    }
  }

  bool get _showProviders => _view == 'providers';
  set _showProviders(bool value) {
    if (value) {
      if (_taskActive) return;
      _card = null;
      _browser = null;
      _view = 'providers';
    } else if (_showProviders) {
      _view = null;
    }
  }

  bool get _showConnections => _view == 'connections';
  set _showConnections(bool value) {
    if (value) {
      if (_taskActive) return;
      _card = null;
      _browser = null;
      _view = 'connections';
    } else if (_showConnections) {
      _view = null;
    }
  }

  void _closeCard() {
    if (_card?.closable != true) return;
    final cancel = _cancelReview;
    _cancelReview = null;
    setState(() => _card = null);
    cancel?.call();
  }

  Future<bool> _cardReview(
    String title,
    Widget Function(VoidCallback, VoidCallback) build,
  ) async {
    final answer = Completer<bool>();
    final wasBusy = _busy;
    void finish(bool value) {
      if (answer.isCompleted) return;
      _cancelReview = null;
      if (mounted) setState(() => _busy = wasBusy);
      if (value && mounted) {
        setState(
          () => _card = TaskCardSpec(
            title: title,
            closable: false,
            child: const Center(child: CircularProgressIndicator()),
          ),
        );
      }
      // Keep the review's map visible until the next phase replaces the card.
      if (!value && mounted) setState(() => _card = null);
      answer.complete(value);
    }

    // A window takes over: an older message's Undo would run behind it.
    ScaffoldMessenger.of(_navigator.currentContext!).clearSnackBars();
    setState(() {
      _busy = true;
      _cancelReview = () => finish(false);
      _card = TaskCardSpec(
        title: title,
        child: build(() => finish(true), () => finish(false)),
      );
    });
    return _review(() => answer.future);
  }

  bool get _navigationBlocked =>
      _busy ||
      _taskActive ||
      _reviewDepth > 0 ||
      _card?.closable == false ||
      smartWindowsShown.value > 0;

  bool get _modalRouteOpen => _navigator.currentState?.canPop() ?? false;

  /// Every window is modal: Esc or its own buttons lead out of it. What opens
  /// from inside one is not blocked, only the header and the app's keys.
  bool get _keysBlocked =>
      _navigationBlocked || _card != null || _visibleTerminal != null;

  bool get _shortcutBlocked => _keysBlocked || _modalRouteOpen;

  bool get _hasTaskView =>
      _showReports ||
      _showGuide ||
      _showConnections ||
      _showProviders ||
      (_showMap &&
          !_showSettings &&
          _visibleTerminal == null &&
          _focusCategory != null);

  /// The map is what lies under any window, so a change shows at once.
  bool get _mapOnScreen =>
      _mainTab == MainTab.map &&
      _showMap &&
      !_showSettings &&
      !_hasTaskView &&
      _visibleTerminal == null;

  static const _dataTasks = {
    'models.search',
    'models.files',
    'addons.catalog',
    'guide.snapshot',
    'system.refresh',
    'existing.scan',
    'existing.check',
    'system.move_preview',
    'system.tool_check',
    'installers.preview',
  };

  Future<Map<String, dynamic>?> _runTask({
    required String title,
    required String operation,
    Map<String, dynamic> params = const {},
    String? existingTask,
    bool quiet = false,
  }) async {
    final result = Completer<Map<String, dynamic>?>();
    setState(() {
      _taskActive = true;
      _card = TaskCardSpec(
        title: title,
        closable: false,
        child: TaskProgress(
          key: GlobalKey(),
          backend: _backend!,
          operation: operation,
          params: params,
          existingTask: existingTask,
          title: title,
          tr: tr,
          onComplete: (value) {
            if (!result.isCompleted) result.complete(value);
          },
        ),
      );
    });
    final value = await result.future;
    // Before the refresh: that can take longer than a refusal counts.
    final failure = value?['ok'] == false ? failureText(tr) : null;
    if (!mounted) return value;
    if (!_dataTasks.contains(operation)) {
      _mapStale = true;
      await _refresh(
        refreshMap: operation == 'connections.apply' || _mapOnScreen,
      );
    }
    if (!mounted) return value;
    if (value?['undo'] is String) _connectionUndo = value!['undo'] as String;
    if (value?['move_undo'] is String) {
      _moveUndo = value!['move_undo'] as String;
    }
    setState(() => _taskActive = false);
    // Data-selection tasks return straight to the retained browser/overview.
    if ((quiet ||
            const [
              'models.search',
              'models.files',
              'addons.catalog',
              'guide.snapshot',
              'system.refresh',
              'system.move_undo',
              'existing.scan',
            ].contains(operation)) &&
        value != null &&
        value['ok'] != false) {
      setState(() => _card = null);
    } else {
      _taskResult(title, value, failure: failure);
    }
    return value?['ok'] == false ? null : value;
  }

  void _taskResult(
    String title,
    Map<String, dynamic>? value, {
    Future<void> Function()? undo,
    String? failure,
  }) {
    if (!mounted) return;
    setState(
      () => _card = TaskCardSpec(
        title: title,
        child: TaskReview(
          content: Text(
            value?['ok'] == false
                ? failure ?? failureText(tr)
                : _choiceWarning(value) ??
                      tr(
                        value == null
                            ? 'Cancelled'
                            : value['external'] == true
                            ? 'This runs in a separate terminal; passwords are entered there. Refresh when it finishes.'
                            : 'Succeeded',
                      ),
          ),
          actions: [
            if (undo != null ||
                value?['undo'] != null && value?['undo'] == _connectionUndo ||
                value?['move_undo'] != null)
              TextButton.icon(
                onPressed: () => _undoTask(
                  title,
                  undo ??
                      () async {
                        if (value?['move_undo'] != null) {
                          final started = await _client.systemMoveUndo(
                            undo: value!['move_undo'],
                          );
                          final restored = await _runTask(
                            title: tr('Undo'),
                            operation: 'system.move_undo',
                            existingTask: started['task'] as String,
                          );
                          if (restored?['ok'] != true) {
                            throw StateError('Undo failed');
                          }
                          _moveUndo = null;
                          await _reloadSystem();
                        } else if (!await _undoConnection(
                          refresh: false,
                          token: value?['undo'] as String?,
                        )) {
                          throw StateError('Undo failed');
                        }
                      },
                ),
                icon: const Icon(Icons.undo),
                label: Text(tr('Undo')),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _undoTask(String title, Future<void> Function() undo) async {
    if (_busy || _taskActive) return;
    setState(() {
      _busy = true;
      _taskActive = true;
      _card = TaskCardSpec(
        title: title,
        closable: false,
        child: const Center(child: CircularProgressIndicator()),
      );
    });
    var ok = false;
    try {
      await undo();
      _mapStale = true;
      await _refresh(refreshMap: _mapOnScreen);
      ok = true;
    } catch (_) {
      // Keep failures in the same result card, without consuming another action.
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _taskActive = false;
        });
        _taskResult(title, {'ok': ok}, undo: ok ? null : undo);
      }
    }
  }

  Widget _viewHost(String title, Widget child, VoidCallback close) => _host(
    TaskCardSpec(
      title: tr(title),
      closable: !_navigationBlocked,
      child: KeyedSubtree(
        key: _viewBodyKeys.putIfAbsent(title, () => GlobalKey()),
        child: child,
      ),
    ),
    close,
  );

  Widget _host(TaskCardSpec spec, VoidCallback close, {bool overlay = false}) =>
      TaskHost(spec: spec, tr: tr, onClose: close, overlay: overlay);

  String tr(String key) => _strings[key] ?? key;

  /// [error] gives the service's reason when it sent one.
  void _actionFailed([Object? error]) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (_card?.child is! TaskProgress) _card = null;
    });
    ScaffoldMessenger.of(
      _navigator.currentContext!,
    ).showSnackBar(SnackBar(content: Text(failureText(tr, error))));
  }

  /// A short note at the bottom, in place of a dialog.
  void _mapNote(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(_navigator.currentContext!)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Settings › What may be done: saved as it changes.
  Future<void> _openRules() async {
    if (_busy || _taskActive) return;
    final settings = _snapshot?['settings'] as Map? ?? const {};
    final items = ruleItemsOf(
      (_graph?['nodes'] as List? ?? const []).cast<Map>(),
    );
    final agents = {...?items['agents']};
    await showDialog<void>(
      context: _navigator.currentContext!,
      // The window dims what is under it; a second shade would only darken.
      barrierColor: Colors.transparent,
      builder: (_) => ActionRulesWindow(
        rules: (settings['action_rules'] as List? ?? const [])
            .cast<Map<String, dynamic>>(),
        hints: settings['action_rule_hints'] != false,
        items: items,
        agents: agents,
        tr: tr,
        // A rule is no reason to scan the map.
        onSave: (rules, hints) async {
          final values = {
            'action_rules': [
              for (final r in rules) {...r},
            ],
            'action_rule_hints': hints,
          };
          _settingsRevision++;
          await _client.settingsUpdate(values: values);
          if (mounted) {
            setState(() => (_snapshot?['settings'] as Map?)?.addAll(values));
          }
        },
        onTest: (request) => _client.rulesTest(
          action: request['action']!,
          agent: request['agent']!,
          category: request['category']!,
          item: request['item']!,
        ),
      ),
    );
  }

  // The updater must not interrupt a project, a report or a running terminal.
  bool _canUpdateWindows() =>
      mounted &&
      !_closing &&
      !_departing &&
      !_keysBlocked &&
      !_showReports &&
      !(_projectCenterKey.currentState?.projectOpen ?? false) &&
      !(_projectCenterKey.currentState?.busy ?? false) &&
      !(_projectCenterKey.currentState?.hasActive ?? false) &&
      !_terminals.any((terminal) => !terminal.ended) &&
      (_projectSummary['running'] as num? ?? 0) == 0 &&
      (_projectSummary['pausing'] as num? ?? 0) == 0;

  @override
  void initState() {
    super.initState();
    _ownsUpdater = widget.updater == null;
    _updater =
        widget.updater ??
        Updater(
          UpdateApp(
            id: 'maprisma',
            repo: 'maprisma/maprisma',
            assetPrefix: 'Maprisma',
            version: readInstalledAppVersion(fallback: maprismaVersion),
          ),
          language: _locale?.languageCode ?? 'en',
          canUpdate: Platform.isWindows ? _canUpdateWindows : null,
          onExit: Platform.isWindows
              ? () => unawaited(_closeWindow(forUpdate: true))
              : null,
        );
    if (widget.startUpdater) {
      unawaited(_updater.start());
    }
    windowManager.addListener(this);
    HardwareKeyboard.instance.addHandler(_shotKey);
    smartWindowsShown.addListener(_smartWindowsChanged);
    smartHelperChosen.addListener(_smartHelperChanged);
    smartOpenRules = _openRules;
    windowChannel.setMethodCallHandler((call) async {
      if (call.method == 'shown') _placePopup();
    });
    _liveTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _refreshTheme();
      _refreshLive();
      unawaited(_refreshProjectSummary());
    });
    if (widget.followWindowStyle) {
      _windowStyle = WindowStyleWatcher();
      _globalSkin = GlobalSkinWatcher();
    }
    _connect();
  }

  Future<void> _connect() async {
    if (_terminals.any((terminal) => !terminal.ended)) {
      return;
    }
    for (final terminal in _terminals) {
      terminal.dispose();
    }
    _terminals.clear();
    _visibleTerminal = null;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final backend = await (widget.connectBackend?.call() ?? Backend.start());
      if (!mounted) {
        backend.dispose();
        return;
      }
      _backend?.dispose();
      _backend = backend;
      await _refresh();
      unawaited(_refreshProjectSummary());
      unawaited(_loadDesktop());
      if (mounted) unawaited(_loadSystem());
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _busy = false;
        });
      }
    }
  }

  @override
  void onWindowClose() => unawaited(_closeWindow());

  Future<void> _closeWindow({bool forUpdate = false}) async {
    final hideToTray =
        !forUpdate &&
        Platform.isWindows &&
        await WindowsTrayClient.defaultClient.shouldHideOnClose();
    if (!_closing && hideToTray) {
      await windowManager.hide();
      return;
    }
    if (_closing) {
      if (_projectCenterKey.currentState?.busy ?? false) _waitForStep();
      return;
    }
    _closing = true;
    if (!Platform.isLinux || widget.finishLinuxFrame == null) {
      return _finishClose();
    }
    try {
      // Updates can start a close without a GTK delete-event.
      await windowChannel.invokeMethod<void>('closePending', true);
      await _finishClose();
    } catch (_) {
      _closing = false;
      rethrow;
    } finally {
      if (!_closing) {
        await windowChannel.invokeMethod<void>('closePending', false);
      }
    }
  }

  Future<void> _finishClose() async {
    // A departure, a step or one of the page's own questions under way: the
    // close does not queue behind it (checked before the summary's wait,
    // and again after it).
    if (_pageOccupied()) {
      _closing = false;
      return;
    }
    final pageHadActiveProject =
        _projectCenterKey.currentState?.hasActive ?? false;
    try {
      _projectSummary = await _client.featuresSummary();
    } catch (_) {
      // A disconnected supervisor retains the last known active count.
    }
    if (!mounted) return;
    // Read after the wait: the page may have gone meanwhile.
    final page = _projectCenterKey.currentState;
    // The open project keeps its page, selection, focus and unsaved draft
    // until the whole close sequence succeeded: "Discard" takes effect only
    // then (task 086).
    VoidCallback? commitProject;
    FocusNode? closeKeyboard;
    if (page != null) {
      if (_pageOccupied()) {
        _closing = false;
        return;
      }
      closeKeyboard = _projectKeyboard();
      _departing = true;
      try {
        commitProject = await page.prepareLeave();
      } finally {
        _departing = false;
      }
      if (commitProject == null) {
        _closing = false;
        _giveBackFocus(closeKeyboard);
        return;
      }
      // _closing stays set until the sequence ends: no other departure, tab
      // change or refresh starts under the remaining questions.
    }
    if (!await _leaveReports()) {
      _closing = false;
      return;
    }
    if (pageHadActiveProject ||
        _terminals.any((terminal) => !terminal.ended) ||
        ((_projectSummary['running'] as num? ?? 0) +
                (_projectSummary['pausing'] as num? ?? 0) >
            0) ||
        _taskActive ||
        _reviewDepth > 0 ||
        _card?.closable == false) {
      final close = await showDialog<bool>(
        context: _navigator.currentContext!,
        builder: (context) => AlertDialog(
          content: Text(
            tr(
              _taskActive
                  ? 'Close Maprisma? Running agents will stop; committed changes will finish.'
                  : 'Close Maprisma and stop its running agents?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Close')),
            ),
          ],
        ),
      );
      if (close != true) {
        _closing = false;
        _giveBackFocus(closeKeyboard);
        return;
      }
    }
    for (final terminal in _terminals) {
      try {
        await terminal.stop();
      } catch (_) {
        /* Service shutdown also closes owned PTYs. */
      }
    }
    if (mounted) setState(() => _busy = true);
    _mapLayoutTimer?.cancel();
    if (_mapLayoutOverride != null) {
      try {
        await _maybeClient?.settingsUpdate(
          values: {'flutter_map_layout': _mapLayoutOverride},
        );
      } catch (_) {
        /* Keep normal close available if the service has disconnected. */
      }
    }
    if (_backend?.isConnected ?? false) {
      try {
        await _client.featuresShutdown();
      } catch (_) {
        if (_backend?.isConnected ?? false) {
          // The window stays: so do the project's draft and its keyboard.
          _closing = false;
          if (mounted) setState(() => _busy = false);
          _actionFailed();
          _giveBackFocus(closeKeyboard);
          return;
        }
        // A lost controller cannot confirm shutdown. Closing this process
        // triggers the feature workers' parent watchdog and recovery handoff.
      }
    }
    // Only now is the close certain: a "Discard" takes effect.
    commitProject?.call();
    final finishFrame = widget.finishLinuxFrame;
    await _backend?.shutdown();
    if (finishFrame != null) await LinuxWindowBinding.drain(finishFrame);
    await windowManager.destroy();
  }

  String? _desktopClient(String command) =>
      _catalog
              .where(
                (row) => row['command'] == command && row['installed'] == true,
              )
              .firstOrNull?['desktop_client']
          as String?;

  Future<void> _launchClient(String id, String target) async {
    if (_busy || !mounted || !Platform.isLinux) return;
    setState(() => _busy = true);
    try {
      final result = await _client.desktopLaunchClient(id: id, target: target);
      if (result['opened'] != true) _actionFailed();
    } catch (error) {
      _actionFailed(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDesktopClients() async {
    if (_busy || !mounted || !Platform.isLinux) return;
    ClientChoice? client;
    setState(() => _busy = true);
    try {
      final result = await _client.desktopClients();
      if (!mounted) return;
      client = await _review(
        () => chooseDesktopClient(
          _navigator.currentContext!,
          result['clients'] as List,
          tr,
        ),
      );
    } catch (error) {
      _actionFailed(error);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || client == null) return;
    if (client.target == 'install') {
      await _agentAction(client.id, 'install');
    } else {
      await _launchClient(client.id, client.target);
    }
  }

  Future<void> _startWithOllama(String command) async {
    String? folder() =>
        ((_snapshot?['projects'] as Map?)?[command] as Map?)?['default']
            as String?;
    final project = folder();
    bool current() =>
        mounted &&
        _offersAgentAction(command, 'ollama_session') &&
        folder() == project;
    if (_busy || project == null || project.isEmpty || !current()) return;
    final agent = _catalog.firstWhere((row) => row['command'] == command);
    String? model;
    setState(() => _busy = true);
    try {
      final result = await _client.agentsOllamaModels(command: command);
      if (!current()) return;
      final models = (result['models'] as List)
          .whereType<String>()
          .toSet()
          .toList();
      model = await _review(
        () => chooseOllamaModel(
          _navigator.currentContext!,
          agent: agent['name'] as String,
          project: project,
          running: result['running'] == true,
          models: models,
          tr: tr,
        ),
      );
      if (model == null || !models.contains(model) || !current()) return;
    } catch (error) {
      _actionFailed(error);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _start({
      'command': command,
      'outside': false,
      'path': project,
    }, ollamaModel: model);
  }

  Future<void> _start(
    Map<String, dynamic> choice, {
    String? ollamaModel,
  }) async {
    if (_busy || !mounted) return;
    final command = choice['command'] as String;
    if (_desktopClient(command) case final String client) {
      if (ollamaModel == null) await _launchClient(client, 'desktop');
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await _client.sessionsStart(
        command: command,
        outside: choice['outside'] as bool,
        ollamaModel: ollamaModel,
        path: choice['path'],
      );
      if (!mounted) return;
      if (result['session'] != null) {
        final terminal = AgentTerminal(
          _backend!,
          result['session'] as String,
          command,
          result['path'] as String,
          tr: tr,
        );
        setState(() {
          _terminals.add(_track(terminal));
          _visibleTerminal = terminal;
        });
      }
      await _refresh();
    } catch (_) {
      _actionFailed();
    }
  }

  Future<void> _stopTerminal(AgentTerminal terminal) async {
    if (!terminal.ended) {
      final stop = await showDialog<bool>(
        context: _navigator.currentContext!,
        builder: (context) => AlertDialog(
          content: Text('${tr('Stop')} ${terminal.command}?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Stop')),
            ),
          ],
        ),
      );
      if (stop != true) return;
    }
    try {
      if (_backend?.isConnected ?? false) await terminal.stop();
      if (!mounted) return;
      final shown = _visibleTerminal == terminal;
      final fromGuide = _guideTerminals.remove(terminal);
      _mapStale = true;
      setState(() {
        _terminals.remove(terminal);
        if (shown) _visibleTerminal = null;
      });
      terminal.dispose();
      if (shown && fromGuide) {
        _guideReturn = true;
        _backToGuideIfFromIt();
      }
    } catch (_) {
      _actionFailed();
    }
  }

  Future<void> _retry() {
    if (_closing || _departing) return Future.value();
    if (!(_backend?.isConnected ?? false)) return _connect();
    final page = _projectCenterKey.currentState;
    if (_showProjectCenter && _card == null && page != null) {
      // The open project or list, keeping unsaved edits, and the host's
      // discovery generation grows with it; the counts after that.
      _projectRefresh = true;
      return page.refresh().whenComplete(
        () => unawaited(_refreshProjectSummary()),
      );
    }
    if (_card != null) {
      return _refresh(refreshMap: _mapOnScreen);
    }
    return _refresh();
  }

  @override
  void onWindowResize() => unawaited(_rememberSize());

  /// A size the user chose (not a popup's, not maximised or full screen).
  Future<void> _rememberSize() async {
    final sizes = widget.windowSizes;
    if (sizes == null || _popup) return;
    // Hyprland reports every window as maximised, floating ones too: there
    // only full screen means the size isn't the user's.
    final hyprland = hyprlandSession(Platform.environment);
    if ((!hyprland && await windowManager.isMaximized()) ||
        await windowManager.isFullScreen()) {
      return;
    }
    // A tiled window (COSMIC's auto-tiling, KWin's quick tiles) has the
    // compositor's size; Hyprland marks floating windows as tiled too.
    if (!hyprland &&
        await windowChannel
                .invokeMethod<bool>('tiled')
                .catchError((_) => false) ==
            true) {
      return;
    }
    // Maprisma Tiling on KDE sizes the window without GTK knowing.
    if (tiledByMaprismaTiling('com.maprisma.Maprisma')) return;
    // Hyprland: only a floating window's size is the user's.
    if (hyprland && await hyprlandSizeNotUsers()) return;
    sizes.resized(await windowManager.getSize());
  }

  @override
  void onWindowFocus() {
    _blurHide?.cancel();
    // The first Project Center list after the focus came back reads fresh.
    if (!_windowFocused) _projectRefresh = true;
    setState(() => _windowFocused = true);
  }

  @override
  void onWindowBlur() {
    setState(() => _windowFocused = false);
    // Popup mode: a click elsewhere closes it (not while a file chooser of
    // ours runs; a moment's grace for focus that comes straight back).
    if (_popup && !PopupGuard.busy) {
      _blurHide?.cancel();
      _blurHide = Timer(const Duration(milliseconds: 250), () {
        if (!_windowFocused && !PopupGuard.busy) windowManager.hide();
      });
    }
  }

  /// Popup mode (window_popup.dart): the desktop (desktop.snapshot) and the
  /// window_mode setting decide; the core floats the window at the top right
  /// under the bar each time it is shown.
  String _desktopName = '';
  Timer? _blurHide;
  bool get _popup => popupWanted(
    (_snapshot?['settings'] as Map?)?['window_mode'] as String?,
    _desktopName,
  );

  Future<void> _loadDesktop() async {
    try {
      final found = await _client.desktopSnapshot();
      if (!mounted) return;
      _desktopName = '${found['name']}';
      // Omarchy names the window itself; Maprisma's header is enough.
      if (_desktopName == 'omarchy') unawaited(_hideTitleBar());
      if (_popup) unawaited(_placePopup());
    } catch (_) {
      // A normal window.
    }
  }

  Future<void> _hideTitleBar() async {
    try {
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    } catch (_) {
      // The window plugin is missing (tests): the bar stays.
    }
  }

  Future<void> _placePopup() async {
    if (!_popup || !(_backend?.isConnected ?? false)) return;
    // No GTK title bar on the popup: Hyprland draws its border.
    await _hideTitleBar();
    // Just shown: Hyprland may not list the window for a moment.
    for (var i = 0; i < 10; i++) {
      try {
        final done = await _client.windowPopup(
          width: popupSize.width,
          height: popupSize.height,
        );
        if (done['placed'] == true || done['reason'] != 'no window yet') {
          return;
        }
      } catch (_) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<Map<String, dynamic>> _freshMap() async {
    var result = await _client.mapSnapshot(force: true);
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (mounted &&
        result['pending'] == true &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      result = await _client.mapSnapshot(poll: true);
    }
    return result;
  }

  /// The desktop's theme, every two seconds also while the app is busy (a
  /// download, an install, a change): app.theme only reads the theme files.
  /// The settings too: a change made by another process (another build of
  /// the app, the core's own saves) shows here without a refresh.
  bool _themePending = false;

  Future<void> _refreshTheme() async {
    if (_themePending || !(_backend?.isConnected ?? false)) return;
    _themePending = true;
    try {
      final appearance = await _client.appTheme();
      if (mounted &&
          _snapshot != null &&
          !mapEquals(
            _snapshot!['theme'] as Map?,
            appearance['theme'] as Map?,
          )) {
        setState(() => _snapshot!['theme'] = appearance['theme']);
      }
      // The desktop's fonts ride the same refresh (Maprisma Theme's Font & effects sets them).
      if (mounted &&
          _snapshot != null &&
          appearance['fonts'] is Map &&
          !mapEquals(_snapshot!['fonts'] as Map?, appearance['fonts'] as Map)) {
        setState(() => _snapshot!['fonts'] = appearance['fonts']);
      }
      final rounding = (await _client.windowRounding())['rounding'];
      if (mounted &&
          rounding != _windowRounding &&
          (rounding is int || rounding == null)) {
        setState(() => _windowRounding = rounding as int?);
      }
      if (_busy) return; // a change of our own is being written
      final settings = await _client.settingsGet();
      if (mounted &&
          !_busy &&
          _snapshot != null &&
          settings['language'] is String &&
          jsonEncode(_snapshot!['settings']) != jsonEncode(settings)) {
        setState(() => _snapshot!['settings'] = settings);
      }
    } catch (_) {
      // The next tick asks again.
    } finally {
      _themePending = false;
    }
  }

  ValueNotifier<int>? _liveTick;

  void _notifyLive() {
    final tick = _liveTick;
    if (tick != null) tick.value++;
  }

  Future<void> _openLive() async {
    if (!_mapOnScreen ||
        _shortcutBlocked ||
        _snapshot == null ||
        _liveTick != null) {
      return;
    }
    final tick = _liveTick = ValueNotifier(0);
    _LiveChoice? selection;
    try {
      selection = await _review(
        () => showDialog<_LiveChoice>(
          context: _navigator.currentContext!,
          builder: (_) => _LiveAgents(this, tick),
        ),
      );
    } finally {
      _liveTick = null;
    }
    if (!mounted ||
        _closing ||
        !_mapOnScreen ||
        _keysBlocked ||
        selection == null) {
      return;
    }
    final (:action, :id) = selection;
    switch (action) {
      case 'terminal':
        final terminal = _terminals
            .where((t) => t.id == id && !t.ended)
            .firstOrNull;
        if (terminal != null) _showTerminal(terminal);
      case 'projects':
        await _selectTab(MainTab.projects);
      case 'discover':
        _openDiscover();
      case 'setup':
        await _openGuide();
      case 'context':
        await _openContext();
      case 'replay':
        await _replay('');
      case 'companion':
        await _launchClient(id, 'companion');
      case 'details':
        _selectAgent(id);
      case 'usage':
        await _openAgentUsage(
          id,
          _catalog.where((a) => a['command'] == id).firstOrNull?['name']
                  as String? ??
              id,
        );
      case 'login' || 'logout' || 'key':
        await _agentAction(id, action);
    }
  }

  Future<void> _openContext() async {
    final item = await _review(
      () => showDialog<String>(
        context: _navigator.currentContext!,
        builder: (context) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 700,
            height: 720,
            child: Column(
              children: [
                ListTile(
                  title: Text(
                    tr('Context usage'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  trailing: IconButton(
                    tooltip: tr('Close'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                Expanded(
                  child: ContextReview(
                    client: _client,
                    tr: tr,
                    onInspect: (id) => Navigator.pop(context, id),
                    onDiscover: () => Navigator.pop(context, 'discover'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || item == null || !_mapOnScreen || _keysBlocked || _closing) {
      return;
    }
    if (item == 'discover') {
      _openDiscover();
    } else if (item.startsWith('mcp:') || item.startsWith('skills:')) {
      await _itemDetails({'id': item, 'kind': item.split(':').first});
    }
  }

  Future<void> _replay(String prompt) async {
    if (!Platform.isLinux || _shortcutBlocked || _closing) return;
    final winner = await _review(
      () => compareSetups(
        _navigator.currentContext!,
        _client,
        tr,
        initialPrompt: prompt,
      ),
    );
    if (mounted && !_closing && winner != null) await _reviewComparison(winner);
  }

  Future<void> _refreshLive() async {
    if (_busy || _livePending || !(_backend?.isConnected ?? false)) return;
    _livePending = true;
    try {
      if (!_tabDecided ||
          _mainTab == MainTab.projects ||
          _showReports ||
          _taskActive ||
          _reviewDepth > (_liveTick == null ? 0 : 1) ||
          _card?.closable == false) {
        return;
      }
      final idleTaskSurface = _card != null || _browser != null;
      if (!idleTaskSurface &&
          (!_showMap ||
              _showProviders ||
              _showConnections ||
              _showSettings ||
              _showGuide ||
              _visibleTerminal != null)) {
        return;
      }
      final settings = _snapshot?['settings'] as Map? ?? const {};
      final interval = settings['map_scan_interval'] as int? ?? 6;
      final pending = _graph?['pending'] == true;
      if (!pending &&
          (interval == 0 ||
              mapPaused(settings, focused: _windowFocused) ||
              (_nextMapScan?.isAfter(DateTime.now()) ?? false))) {
        return;
      }
      final graph = await _client.mapSnapshot(poll: pending ? true : null);
      if (!pending) {
        _nextMapScan = DateTime.now().add(Duration(seconds: interval));
      }
      final next = retainMapSnapshot(_graph, graph);
      if (mounted && (!identical(next, _graph) || _failed)) {
        setState(() {
          _graph = next;
          _failed = false;
        });
        _notifyLive();
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _livePending = false;
    }
  }

  Future<void> _openSubagents(String command) async {
    setState(() => _busy = true);
    try {
      final initial = await _client.agentsActivity(command: command);
      if (!mounted) return;
      await showDialog<void>(
        context: _navigator.currentContext!,
        builder: (context) => SubagentsDialog(
          backend: _backend!,
          command: command,
          initial: initial,
          tr: tr,
        ),
      );
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _selectAgent(String command) {
    _dismissInspector();
    setState(() {
      _selected = command;
      _agentInfo = null;
      _showMap = false;
      _showSettings = false;
      _showProviders = false;
      _showConnections = false;
    });
    _refresh();
  }

  int _settingsRevision = 0;

  Future<void> _updateSettings(Map<String, dynamic> values) async {
    final revision = ++_settingsRevision;
    setState(() => _busy = true);
    try {
      await _client.settingsUpdate(values: values);
      // The map's reasons are in the language they were made in.
      if (values.containsKey('language')) _mapStale = true;
      if (!mounted || revision != _settingsRevision) return;
      setState(() => (_snapshot?['settings'] as Map?)?.addAll(values));
      await _refresh();
      if (values.containsKey('llama_auto_tune')) _scheduleAutoTune();
      if (values.containsKey('ai_checks')) unawaited(_checkMcp());
      if (values.containsKey('ai_local_helper') ||
          values.containsKey('ai_checks_agent')) {
        unawaited(_loadHelpers());
        unawaited(_checkAskHelpers());
      }
    } catch (_) {
      if (revision == _settingsRevision) _actionFailed();
    }
  }

  Future<T> _review<T>(Future<T> Function() open) async {
    if (mounted) setState(() => _reviewDepth++);
    try {
      return await open();
    } finally {
      if (mounted) setState(() => _reviewDepth--);
    }
  }

  /// The add-ons a running terminal depends on: the agent add-on that
  /// provides its command, with the names of its running agents. A session
  /// uses its adapter only at start, so only these cannot be switched off,
  /// updated or removed (task 028); the core refuses the same.
  Map<String, List<String>> get _lockedAddons {
    final locked = <String, List<String>>{};
    for (final t in _terminals.where((t) => !t.ended)) {
      for (final a in _addons) {
        if (a['kind'] != 'agent' ||
            !(a['provides'] as List? ?? const []).contains(t.command)) {
          continue;
        }
        final names = locked.putIfAbsent(a['id'] as String, () => []);
        final name = _terminalName(t);
        if (!names.contains(name)) names.add(name);
      }
    }
    return locked;
  }

  /// A terminal's agent as the map names it (its command when unknown).
  String _terminalName(AgentTerminal terminal) =>
      _catalog
              .where((a) => a['command'] == terminal.command)
              .firstOrNull?['name']
          as String? ??
      terminal.command;

  /// The agents running in the app's terminals, each name once, in tab order.
  List<String> get _runningAgentNames => [
    ...{
      for (final t in _terminals)
        if (!t.ended) _terminalName(t),
    },
  ];

  /// Brings a terminal to the front and gives it the keyboard.
  void _showTerminal(AgentTerminal terminal) {
    // Terminals switch, not what another window shows.
    if (_navigationBlocked || _card != null) return;
    setState(() => _visibleTerminal = terminal);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_visibleTerminal != null) _terminalKeys.requestFocus();
    });
  }

  /// A new terminal: when it ends, what it locked (add-ons, the tab state)
  /// is redrawn at once, not at the next unrelated rebuild.
  AgentTerminal _track(AgentTerminal terminal) {
    terminal.addListener(() {
      if (mounted && terminal.ended) setState(() {});
    });
    return terminal;
  }

  /// Brings the terminal of an agent that holds add-on [id] to the front
  /// (with no id, one that holds any add-on; else the first running one).
  void _showRunningTerminal([String? id]) {
    final provides = {
      for (final a in _addons)
        if (a['kind'] == 'agent' &&
            (id == null ? _lockedAddons.containsKey(a['id']) : a['id'] == id))
          ...(a['provides'] as List? ?? const []),
    };
    final running = _terminals.where((t) => !t.ended);
    final terminal =
        running.where((t) => provides.contains(t.command)).firstOrNull ??
        running.firstOrNull;
    if (terminal != null) _showTerminal(terminal);
  }

  /// A change to add-on [id] asked for while its agent runs: say why
  /// nothing happens, never return silently.
  void _addonsLocked(String id) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(_navigator.currentContext!);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: const ValueKey('addons-locked-message'),
        content: Text(
          addonsLockedText(tr, _lockedAddons[id] ?? _runningAgentNames),
        ),
        action: SnackBarAction(
          label: tr('Show terminal'),
          onPressed: () => _showRunningTerminal(id),
        ),
      ),
    );
  }

  Map<String, dynamic> get _mapGraph =>
      _welcome && !_addons.any((i) => i['enabled'] == true)
      ? {'nodes': <dynamic>[], 'edges': <dynamic>[]}
      : _graph == null
      ? {'nodes': <dynamic>[], 'edges': <dynamic>[]}
      : {
          ...withAgentLinks(_graph!),
          'provider_models': _providerModels,
          'agent_badges': {
            ..._agentBadges,
            // A local LLM's free GPU memory: a chip, not a battery.
            for (final MapEntry(:key, :value) in _gpuBadges.entries)
              key: value is Map ? {...value, 'kind': 'gpu'} : value,
          },
          'update_badges': _updateBadges,
          'usage_boxes': _usageBoxes,
          'usage_box_size': _usageBoxSize,
          'traffic': _agentTraffic,
          'missing': _missingPrograms,
          'fresh': [
            for (final addon in _addons)
              if (_switchedOn.contains(addon['id']) && addon['enabled'] == true)
                for (final name in (addon['provides'] as List? ?? const []))
                  if (name is String) ...['agent:$name', 'runtime:$name'],
          ],
        };

  /// Agents and local LLMs whose add-on is on but whose program is not on
  /// this PC: dashed cards at the end of the map's online agents card and
  /// its local providers card, with Install.
  List<Map<String, dynamic>> get _missingPrograms {
    final known = {for (final a in _catalog) a['command'] as String: a};
    final onMap = {
      for (final n in (_graph?['nodes'] as List? ?? const []))
        if (n is Map) n['id'],
    };
    final seen = <String>{};
    return [
      for (final addon in _addons)
        if (addon['kind'] == 'agent' &&
            addon['enabled'] == true &&
            addon['loaded'] == true)
          for (final command in (addon['provides'] as List? ?? const []))
            if (known[command] case final agent?
                when agent['installed'] != true &&
                    (!Platform.isWindows ||
                        windowsInstallAvailable('agent', command as String)) &&
                    !onMap.contains('agent:$command') &&
                    seen.add(command as String))
              {
                'command': command,
                'name': agent['name'] ?? addon['name'],
                'addon': addon['id'],
                'kind': 'agent',
              },
      // A local LLM add-on installs its program (capability installer); an
      // installed one is always a box on the map.
      for (final addon in _addons)
        if (addon['kind'] == 'provider' &&
            addon['enabled'] == true &&
            addon['loaded'] == true &&
            (addon['capabilities'] as List? ?? const []).contains('installer'))
          for (final key in (addon['provides'] as List? ?? const []))
            if (key is String &&
                runtimeInstallAvailable(key) &&
                !onMap.contains('runtime:$key') &&
                seen.add('runtime:$key'))
              {
                'command': key,
                'name': addon['name'] ?? key,
                'addon': addon['id'],
                'kind': 'runtime',
              },
    ];
  }

  /// A missing program's card on the map: install it, open its add-on or
  /// switch the add-on off.
  Future<void> _missingAction(
    BuildContext context,
    String action,
    Map<String, dynamic> item,
  ) async {
    final addon = _addons.where((a) => a['id'] == item['addon']).firstOrNull;
    switch (action) {
      case 'install' when item['kind'] == 'runtime':
        await _installProgram('runtime', item['command'] as String);
      case 'install':
        await _agentAction(item['command'] as String, 'install');
      case 'details' when addon != null:
        await _addonMenu(context, addon);
      case 'off' when addon != null:
        await _toggleAddon(addon['id'] as String, false);
    }
  }

  Map<int, int> get _groupAvailable => {
    for (final col in [1, 2])
      col: {
        ..._addons
            .where(
              (i) =>
                  (col == 1 ? i['kind'] == 'agent' : i['kind'] != 'agent') &&
                  i['enabled'] != true,
            )
            .map((i) => i['id']),
        ...(_addonEntries ?? [])
            .where(
              (i) =>
                  (col == 1 ? i['kind'] == 'agent' : i['kind'] == 'provider') &&
                  i['action'] == 'install',
            )
            .map((i) => i['id']),
      }.length,
  };

  Map<int, int> get _groupFound => {
    for (final col in [1, 2])
      col: _addons
          .where(
            (i) =>
                (col == 1 ? i['kind'] == 'agent' : i['kind'] != 'agent') &&
                i['enabled'] != true &&
                _setupDetected.contains(i['id']),
          )
          .length,
  };

  void _offerAddonUndo(Future<void> Function() undo) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(_navigator.currentContext!);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(tr('Add-ons')),
        action: SnackBarAction(
          label: tr('Undo'),
          onPressed: () async {
            if (_busy) {
              _actionFailed();
              return;
            }
            // No lock check here: only the core knows what the Undo changes,
            // and it refuses to switch off a running agent's add-on.
            setState(() => _busy = true);
            try {
              await undo();
              _mapStale = true;
            } catch (_) {
              _actionFailed();
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
        ),
      ),
    );
  }

  Widget _groupFocus() {
    final category = _focusCategory!;
    return MapAddonsFocus(
      hosted: true,
      key: ValueKey('focus-$category'),
      category: category,
      priorities: focusPriorities(
        _mapGraph,
        category,
        _mapLayoutOverride ?? _snapshot?['settings']?['flutter_map_layout'],
      ),
      items: _addons,
      detected: _setupDetected,
      nodes: (_mapGraph['nodes'] as List? ?? [])
          .cast<Map<String, dynamic>>()
          .where((n) => n['column'] == category)
          .toList(),
      entries: _addonEntries,
      busy: _busy,
      locked: _lockedAddons,
      onShowTerminal: _showRunningTerminal,
      online: (_snapshot?['settings'] as Map?)?['addons_online'] != false,
      tr: tr,
      welcome: _welcome && category == 1,
      detecting: _setupDetecting && _reviewDepth == 0,
      detectionFailed: _setupDetectionFailed,
      onDetect: _detectSetup,
      onApply: _finishSetup,
      onLater: () => _finishSetup(null),
      onBack: _closeGroupFocus,
      onToggle: _toggleAddon,
      onFile: _installAddonFile,
      onCatalog: _loadAddonCatalog,
      onOnline: (on) => _updateSettings({'addons_online': on}),
      onInstall: _installAddon,
      onMenu: _addonMenu,
      onNodeMenu: _nodeMenu,
      onLogin: (command) => _agentAction(command, 'login'),
      onNode: _aiNode,
      onModels: () => _guideAction('', 'providers'),
      onConnections: () => _guideAction('', 'connections'),
      onFolders: _openExisting,
      onAdd: (kind, target) => _openAdd(kind, target),
      runtimes: [
        for (final n in (_mapGraph['nodes'] as List? ?? const []).cast<Map>())
          if (n['kind'] == 'runtime' && '${n['id']}'.startsWith('runtime:'))
            {
              'key': '${n['id']}'.substring('runtime:'.length),
              'name': '${n['label']}',
            },
      ],
    );
  }

  bool _offersEffort(String agent) =>
      _offersAgentAction(agent, 'verify_effort');

  bool _offersAgentAction(String agent, String action) =>
      Platform.isLinux &&
      agent == _selected &&
      _agentInfo?['command'] == agent &&
      (_agentInfo?['actions'] as Map?)?[action] == true &&
      _catalog.any(
        (row) => row['command'] == agent && row['installed'] == true,
      );

  Future<void> _openAgentSetup(String agent, String choice) async {
    if (_busy || !mounted || agent != _selected) return;
    final keys = setupProviders(_mapGraph, agent);
    final trial = _offersEffort(agent);
    if (keys.isEmpty && !trial) return;
    // Local provider keys are nonempty. An empty selection uses the agent's
    // own defaults, without overriding its configured provider or model.
    final selected = keys.isEmpty
        ? ''
        : keys.length == 1 && !trial
        ? keys.single
        : await _review(
            () => showDialog<String>(
              context: _navigator.currentContext!,
              builder: (dialog) => SimpleDialog(
                title: Text(
                  tr(trial ? 'Choose a provider' : 'Choose a local provider'),
                ),
                children: [
                  if (trial)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(dialog, ''),
                      child: Text(tr('Agent default')),
                    ),
                  for (final id in keys)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(dialog, id),
                      child: Text(
                        '${(_mapGraph['nodes'] as List).whereType<Map>().where((n) => n['id'] == 'runtime:$id').firstOrNull?['label'] ?? id}',
                      ),
                    ),
                ],
              ),
            ),
          );
    if (selected == null || !mounted || _busy || _selected != agent) return;
    if (selected.isEmpty) {
      if (!_offersEffort(agent)) return;
      final row = _catalog.firstWhere((row) => row['command'] == agent);
      final info = _agentInfo!;
      final effort = await _review(
        () => showDialog<String>(
          context: _navigator.currentContext!,
          builder: (_) => OnlineAgentSetup(
            agent: row,
            info: info,
            tuning: choice == 'tune',
            tr: tr,
          ),
        ),
      );
      if (mounted && effort != null && _offersEffort(agent)) {
        await _agentAction(agent, 'verify', effort: effort);
      }
      return;
    }
    final runtime = await _localRuntime(selected);
    if (!mounted || _busy) return;
    if (runtime == null || runtime['installed'] != true) {
      _actionFailed();
      return;
    }
    final provider = Map<String, dynamic>.from(runtime);
    if (choice == 'diagnose' || runtime['configurable'] != true) {
      await _providerDiagnostics(provider, agent: agent);
    } else {
      await _performance(provider, agent: agent);
    }
  }

  Future<Map<String, dynamic>> _setupFacts(
    String key,
    String provider,
    String? agent,
  ) async {
    try {
      final result = await _awaitTask(
        'models.setup',
        await _client.modelsSetup(key: key, agent: agent),
      );
      return {...result, 'provider': provider, 'selectedAgent': ?agent};
    } catch (_) {
      return {'unavailable': true, 'selectedAgent': ?agent};
    }
  }

  /// Resolve a unique exact model for an agent. Never silently pick a
  /// different installed model when a connection disappeared or is ambiguous.
  String? _boundModel(Map setup) {
    final paths = (setup['paths'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final active = paths.where((p) => p['active'] == true);
    final choices = active.isEmpty ? paths : active;
    if (choices.any((p) => p['available'] == false)) return null;
    final names = choices.map((p) => p['model']).toSet();
    if (names.length != 1 || names.single is! String || names.single == '') {
      return null;
    }
    return names.single as String;
  }

  void _nodeMenu(BuildContext context, Map<String, dynamic> node) {
    final id = (node['id'] as String).split(':').skip(1).join(':');
    final kind = node['kind'];
    if (kind == 'mcp' || kind == 'skills') {
      unawaited(_itemActions(kind as String, id));
      return;
    }
    final item = _addons
        .where((a) => (a['provides'] as List? ?? []).contains(id))
        .firstOrNull;
    if (item != null) {
      final instances = node['activity_instances'] as List?;
      _addonMenu(
        context,
        item,
        providerNode: node['kind'] == 'runtime' ? node : null,
        activityCommand: node['kind'] == 'agent' ? id : null,
        activityInstance: instances?.length == 1
            ? instances!.single['id'] as String?
            : null,
      );
    } else {
      _aiNode(node);
    }
  }

  Future<void> _addonMenu(
    BuildContext context,
    Map<String, dynamic> item, {
    String? activityCommand,
    Map<String, dynamic>? providerNode,
    String? activityInstance,
  }) async {
    final update = (_addonEntries ?? [])
        .where(
          (e) =>
              e['id'] == item['id'] &&
              e['action'] == 'update' &&
              e['preview'] != null,
        )
        .firstOrNull;
    // The sheet follows the terminals: when the last agent ends, it unlocks
    // while it is open.
    final terminals = Listenable.merge(_terminals);
    final provides = (item['provides'] as List? ?? const []);
    final configurableRuntime = (_providers['local'] as List? ?? const [])
        .cast<Map>()
        .where((r) => provides.contains(r['key']) && r['configurable'] == true)
        .firstOrNull;
    final choice = await _review(
      () => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => ListenableBuilder(
          listenable: terminals,
          builder: (sheet, _) {
            final lock = _lockedAddons[item['id']];
            final blocked = _busy || lock != null;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheet).height * .85,
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    '${item['name']} · ${item['version']}',
                    style: Theme.of(sheet).textTheme.titleLarge,
                  ),
                  AddonDetails(item: item, tr: tr),
                  if (providerNode != null)
                    TextButton(
                      onPressed: () => Navigator.pop(sheet, 'details'),
                      child: Text(tr('Details')),
                    )
                  else if (configurableRuntime != null)
                    TextButton.icon(
                      icon: const Icon(Icons.speed),
                      onPressed: blocked
                          ? null
                          : () => Navigator.pop(sheet, 'configuration'),
                      // The performance settings (Uwe: named Setup here).
                      label: Text(tr('Setup')),
                    ),
                  if (activityCommand != null)
                    TextButton(
                      onPressed: () => Navigator.pop(sheet, 'activity'),
                      child: Text(tr('What is it doing?')),
                    ),
                  if (lock != null) ...[
                    Text(
                      addonsLockedText(tr, lock),
                      key: const ValueKey('addon-sheet-locked'),
                    ),
                    TextButton(
                      key: const ValueKey('addon-sheet-show-terminal'),
                      // Shown after the sheet is gone: while it is open,
                      // navigation is blocked and nothing would happen.
                      onPressed: () => Navigator.pop(sheet, 'terminal'),
                      child: Text(tr('Show terminal')),
                    ),
                  ],
                  TextButton(
                    // Switching on is always allowed; off waits for the agent.
                    onPressed:
                        _busy ||
                            lock != null && item['enabled'] == true ||
                            item['supported'] != true ||
                            (item['verified'] != true &&
                                item['enabled'] != true)
                        ? null
                        : () {
                            Navigator.pop(sheet);
                            _toggleAddon(
                              item['id'] as String,
                              item['enabled'] != true,
                            );
                          },
                    child: Text(
                      tr(item['enabled'] == true ? 'Switch off' : 'Switch on'),
                    ),
                  ),
                  if (update != null)
                    TextButton(
                      onPressed: blocked
                          ? null
                          : () {
                              Navigator.pop(sheet);
                              _installAddon(update);
                            },
                      child: Text(
                        tr(
                          'Update add-on to {0}',
                        ).replaceAll('{0}', update['version'] as String),
                      ),
                    ),
                  for (final agent in item['sign_ins'] as List? ?? [])
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () {
                              Navigator.pop(sheet);
                              _agentAction(agent['command'] as String, 'login');
                            },
                      child: Text(
                        tr(
                          'Sign in to {0}…',
                        ).replaceAll('{0}', agent['name'] as String),
                      ),
                    ),
                  if (item['kind'] == 'agent')
                    for (final command in item['provides'] as List? ?? [])
                      if (_catalog.any((a) => a['command'] == command))
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  Navigator.pop(sheet);
                                  _selectAgent(command as String);
                                },
                          child: Text(tr('Details')),
                        ),
                  if (item['removable'] == true)
                    TextButton(
                      onPressed: blocked
                          ? null
                          : () {
                              Navigator.pop(sheet);
                              _removeAddon(item);
                            },
                      child: Text(tr('Remove')),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheet),
                    child: Text(tr('Close')),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (choice == 'details' && providerNode != null) {
      _aiNode(providerNode);
      return;
    }
    if (choice == 'configuration' && configurableRuntime != null) {
      await _performance(Map<String, dynamic>.from(configurableRuntime));
      return;
    }
    if (choice == 'activity' && activityCommand != null) {
      await _openAgentActivity(activityCommand, instance: activityInstance);
      return;
    }
    if (choice == 'terminal') _showRunningTerminal(item['id'] as String);
  }

  Future<void> _removeAddon(Map<String, dynamic> item) async {
    if (_busy) return;
    final id = item['id'] as String;
    if (_lockedAddons.containsKey(id)) return _addonsLocked(id);
    try {
      final plan = await _client.addonsRemovePreview(id: item['id']);
      if (!mounted) return;
      final yes = await _cardReview(
        tr('Remove'),
        (yes, no) => AddonRemovalReview(
          plan: plan,
          tr: tr,
          onConfirm: yes,
          onCancel: no,
        ),
      );
      if (yes != true || !mounted) return;
      setState(() => _busy = true);
      final result = await _client.addonsRemoveApply(preview: plan['preview']);
      _mapStale = true;
      _addonEntries = null;
      _taskResult(
        tr('Remove'),
        result,
        undo: () async {
          await _client.addonsRemoveUndo(undo: result['undo']);
        },
      );
      await _refresh();
    } catch (_) {
      if (mounted) _actionFailed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAddon(String id, bool on) async {
    if (_busy) return;
    // Never silently: switching off a running agent's add-on says why.
    if (!on && _lockedAddons.containsKey(id)) return _addonsLocked(id);
    final before =
        _addons.where((i) => i['id'] == id).firstOrNull?['enabled'] == true;
    setState(() => _busy = true);
    try {
      _mapStale = true;
      await _client.addonsSetEnabled(id: id, enabled: on);
      if (!mounted) return;
      setState(() {
        if (on) {
          _switchedOn.add(id);
        } else {
          _switchedOn.remove(id);
        }
        _selected = null;
        _agentInfo = null;
      });
      await _refresh();
      _offerAddonUndo(() async {
        await _client.addonsSetEnabled(id: id, enabled: before);
        await _refresh();
      });
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, dynamic>?> _addonOperation(
    String method,
    Map<String, dynamic> params, {
    String? title,
  }) async {
    if (_busy) return null;
    setState(() {
      _busy = true;
      _taskActive = true;
    });
    try {
      final started = await _backend!.call(method, params);
      if (!mounted) return null;
      return await _runTask(
        operation: method,
        params: const {},
        existingTask: started['task'] as String,
        title:
            title ??
            tr(
              (method.startsWith('existing.') || method == 'system.refresh')
                  ? 'Find existing AI'
                  : method == 'system.move_undo'
                  ? 'Undo'
                  : method == 'guide.snapshot'
                  ? 'Your first agent'
                  : method.startsWith('installers.')
                  ? 'Install'
                  : 'Add-ons',
            ),
      );
    } catch (_) {
      _actionFailed();
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _taskActive = false;
        });
      }
    }
  }

  Future<void> _loadSystem() async {
    Map<String, dynamic> data;
    try {
      data = await _client.systemCached();
    } catch (_) {
      return;
    }
    if (mounted) {
      setState(() {
        _system = data;
        _moveUndo = data['move_undo'] as String?;
      });
    }
    if (mounted) await _refreshSystem(false, quiet: true);
  }

  Future<void> _reloadSystem() async {
    final data = await _client.systemCached();
    if (mounted) {
      setState(() {
        _system = data;
        _moveUndo = data['move_undo'] as String?;
      });
    }
  }

  /// models.tuning of a local LLM, one read at a time: a second caller (the
  /// background tuning, Performance) waits for the read under way instead of
  /// starting another one that slows both down.
  final _tuningReads = <String, Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> _readTuning(String key) => _tuningReads[key] ??=
      _quietTask('models.tuning', {'key': key})
      // A block, not `=> remove(key)`: that returns this very future, and
      // whenComplete would wait for it, that is, for itself, forever.
      .whenComplete(() {
        _tuningReads.remove(key);
      });

  /// What is on screen apart from cards and Ask AI: a review from Ask AI
  /// returns to it only while this stays the same.
  Object get _screen =>
      (_view, _showMap, _showSettings, _focusCategory, _visibleTerminal);

  /// A review run from Ask AI's Performance page; true: Ask AI may come back.
  /// It waits until the review's last card is closed: its cards follow each
  /// other without a gap (result, Undo, Undo's result; Codex recheck), and
  /// while one is open nothing else can start (cards are modal). Another page
  /// meanwhile, and Ask AI stays closed (Codex review).
  Future<bool> _reviewAside(Future<Object?> Function() run) async {
    final screen = _screen;
    await run();
    if (mounted && !_cardsClear) {
      // Ends in the frame the last card closes (build), before the next
      // click is handled: a card opened after it is never waited for
      // (Codex recheck: no 200 ms poll gap).
      final wait = _asideWait = Completer<void>();
      await wait.future;
    }
    return mounted && (_backend?.isConnected ?? false) && _screen == screen;
  }

  Completer<void>? _asideWait;
  // The review's cards replace each other without a gap (result, Undo,
  // Undo's result): when none is left it is over. Background work (_refresh,
  // the background tuning) is not waited for (Codex recheck).
  bool get _cardsClear => _card == null;

  void _endAsideWait() {
    final wait = _asideWait;
    _asideWait = null;
    if (wait != null && !wait.isCompleted) wait.complete();
  }

  final _configurationDrafts = <String, Map<String, dynamic>>{};
  Map<String, dynamic> _configurationDraft(
    String key,
    Map<String, dynamic>? prefill,
  ) {
    final draft = _configurationDrafts.putIfAbsent(
      key,
      () => <String, dynamic>{},
    );
    if (prefill != null &&
        draft['_source_proposal'] != prefill['config_proposal']) {
      draft.clear();
      for (final field in [
        'model',
        'profile',
        'values',
        'reasons',
        'summary',
        'sources',
        'config_proposal',
      ]) {
        if (prefill.containsKey(field)) draft[field] = prefill[field];
      }
      draft['_source_proposal'] = prefill['config_proposal'];
    }
    return draft;
  }

  Future<Map<String, dynamic>> _readConfiguration(String key, Map draft) async {
    Future<Map<String, dynamic>> read() => _quietTask('models.config', {
      'key': key,
      if (draft['model'] != null) 'model': draft['model'],
      if (draft['profile'] != null) 'profile': draft['profile'],
    });
    void dropModel() {
      for (final field in const [
        'model',
        'values',
        'reasons',
        'summary',
        'sources',
        'config_proposal',
      ]) {
        draft.remove(field);
      }
    }

    Map<String, dynamic>? facts;
    try {
      facts = await read();
    } on BackendError {
      rethrow;
    } catch (error) {
      if (error is! StateError ||
          error.message != 'models.config failed' ||
          draft['model'] == null ||
          !mounted ||
          !(_backend?.isConnected ?? false)) {
        rethrow;
      }
      dropModel();
    }
    if (facts != null && draft['model'] != null) {
      final schema = facts['schema'] as List? ?? const [];
      final scope = schema.firstOrNull is Map
          ? (schema.first as Map)['scope']
          : null;
      final models = facts['scope_models'];
      if (scope != 'global' &&
          models is List &&
          !models.contains(draft['model'])) {
        dropModel();
        facts = null;
      }
    }
    // A saved model can disappear while this page is closed. Retry only once,
    // without that draft, so the core can select the provider's current default.
    facts ??= await read();
    draft['_facts'] = facts;
    return facts;
  }

  void _configurationApplied(Map<String, dynamic> draft, {String? undo}) {
    final model = draft['model'],
        profile = draft['profile'],
        source = draft['_source_proposal'],
        bound = draft['_bound'];
    draft.clear();
    if (model != null) draft['model'] = model;
    if (profile != null) draft['profile'] = profile;
    if (source != null) draft['_source_proposal'] = source;
    if (bound != null) draft['_bound'] = bound;
    draft['_reload'] = true;
    if (undo != null) draft['_undo'] = undo;
  }

  Future<Widget> _performancePage(
    String key, {
    Map<String, dynamic>? prefill,
    required void Function(Future<bool> Function() review) aside,
    required VoidCallback back,
  }) async {
    final runtime = await _localRuntime(key);
    if (runtime == null || runtime['configurable'] != true) {
      throw StateError('Configuration unavailable');
    }
    final draft = _configurationDraft(key, prefill),
        facts = await _readConfiguration(key, draft);
    return PerformanceView(
      facts: facts,
      tr: tr,
      client: _client,
      draft: draft,
      onClose: back,
      onChange: (s, k, v) {},
      onApply: (preview, options) async {
        aside(
          () => _reviewAside(() async {
            String? applyUndo;
            if (await _connectionPreview(
              const {},
              method: 'models.config_preview',
              ready: preview,
              configuration: options,
              onApplied: (undo) => applyUndo = undo,
            )) {
              _configurationApplied(draft, undo: applyUndo);
            }
            return null;
          }),
        );
        return false;
      },
      onUndo: (token) async {
        aside(
          () => _reviewAside(() async {
            if (await _undoConnection(token: token)) {
              _configurationApplied(draft);
            }
            return null;
          }),
        );
        return false;
      },
      onTune: _supportsModelTuning && key == 'llamacpp'
          ? (models) => aside(
              () => _reviewAside(() async {
                if (await _measureAndTune(
                  key,
                  models,
                  draft['profile'] as String? ?? 'balanced',
                )) {
                  _configurationApplied(draft);
                } else {
                  draft['_reload'] = 'facts';
                }
                return null;
              }),
            )
          : null,
    );
  }

  /// Diagnostics only reads status and previously recorded measurements.
  void _comparisonChanged() => _mapNote(
    tr('This setup changed or already has a draft. Open Tuning to review it.'),
  );

  Future<bool> _comparisonCurrent(Map winner) async {
    try {
      final result = await _awaitTask(
        'models.candidates',
        await _client.modelsCandidates(),
      );
      return mounted && comparisonCurrent(winner, result);
    } catch (_) {
      return false;
    }
  }

  Future<void> _reviewComparison(Map<String, dynamic> winner) async {
    final key = winner['key'] as String, agent = winner['agent'] as String;
    final runtime = await _localRuntime(key);
    if (!mounted || _busy) return;
    if (runtime == null ||
        runtime['installed'] != true ||
        runtime['configurable'] != true ||
        hasSetupEdits(_configurationDrafts['agent:$agent:$key']) ||
        hasSetupEdits(_configurationDrafts[key])) {
      _comparisonChanged();
      return;
    }
    await _performance(
      Map<String, dynamic>.from(runtime),
      agent: agent,
      comparison: winner,
    );
  }

  Future<void> _providerDiagnostics(
    Map<String, dynamic> runtime, {
    String? agent,
  }) async {
    if (_busy) return;
    final key = runtime['key'] as String;
    final title = '${tr('Diagnostics')} · ${runtime['name']}';
    String? selected;
    while (mounted && (_backend?.isConnected ?? false)) {
      final facts = <String, dynamic>{'key': key};
      setState(() {
        _busy = true;
        _card = TaskCardSpec(
          title: title,
          closable: false,
          child: const Center(child: CircularProgressIndicator()),
        );
      });
      try {
        final data = await _client.providersSnapshot();
        if (!mounted) return;
        setState(() => _providers = data);
        final current = (data['local'] as List)
            .cast<Map<String, dynamic>>()
            .where((r) => r['key'] == key)
            .firstOrNull;
        runtime =
            current ?? {...runtime, 'installed': false, 'models': <String>[]};
        if (Platform.isLinux && runtime['installed'] == true) {
          if (runtime['tunable'] == true) {
            facts.addAll(await _readTuning(key));
          }
          try {
            final gpu = await _quietTask('gpu.snapshot', {});
            final usage = (gpu['runtimes'] as Map?)?[key] as Map?;
            if ((facts['vram'] ?? 0) == 0) facts['vram'] = gpu['vram_total'];
            facts['providerVram'] = usage?['vram'];
            facts['loaded'] = [
              for (final entry
                  in (usage?['models'] as Map? ?? const {}).entries)
                if (entry.value == 'loaded') entry.key,
            ];
          } on Object {
            // GPU process accounting is optional on some drivers.
          }
        }
        if (Platform.isWindows && runtime['installed'] == true) {
          try {
            final capacity = await _client.modelsHardware();
            facts['vram'] = (capacity['hardware'] as Map?)?['vram_total'];
          } catch (_) {
            // Diagnostics remain available when the driver cannot be queried.
          }
        }
        if (runtime['installed'] == true) {
          if (runtime['configurable'] == true) {
            final setup = await _setupFacts(key, '${runtime['name']}', agent);
            facts['setup'] = setup;
            if (agent != null) {
              facts['agentBound'] = true;
              selected = _boundModel(setup);
            }
          }
          if (Platform.isLinux) {
            try {
              facts['monitor'] = await _client.modelsMonitor(key: key);
            } catch (_) {
              // An older core may not expose sensors.
            }
          }
        }
        facts['provider'] = runtime;
        facts['selectedModel'] = selected;
      } catch (error) {
        if (mounted) {
          setState(() => _card = null);
          _actionFailed(error);
        }
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      if (!mounted) return;
      var refresh = false;
      Map<String, dynamic>? winner;
      await _cardReview(
        title,
        (yes, no) => TaskReview(
          content: ProviderDiagnosticsView(
            client: _client,
            facts: facts,
            tr: tr,
            onSelected: (name) => selected = name,
            onRefresh: () {
              refresh = true;
              no();
            },
          ),
          actions: [
            if (Platform.isLinux &&
                facts['setup'] is Map &&
                (facts['setup']['paths'] as List? ?? const [])
                    .whereType<Map>()
                    .any((p) => p['benchmark'] == true))
              OutlinedButton.icon(
                key: const ValueKey('compare-setups'),
                icon: const Icon(Icons.compare_arrows),
                label: Text(tr('Compare setups')),
                onPressed: () async {
                  final result = await _review(
                    () =>
                        compareSetups(_navigator.currentContext!, _client, tr),
                  );
                  if (!mounted || result == null) return;
                  winner = result;
                  no();
                },
              ),
            TextButton(onPressed: no, child: Text(tr('Close'))),
          ],
        ),
      );
      if (!mounted) return;
      if (winner != null) {
        await _reviewComparison(winner!);
        return;
      }
      if (!refresh) return;
    }
  }

  Future<void> _performance(
    Map<String, dynamic> runtime, {
    String? agent,
    Map<String, dynamic>? prefill,
    Map<String, dynamic>? comparison,
  }) async {
    if (_busy) return;
    final key = '${runtime['key']}',
        draft = comparison != null
            ? <String, dynamic>{
                '_bound': comparison['model'],
                'profile': comparison['goal'],
              }
            : agent == null
            ? _configurationDraft(key, prefill)
            : _configurationDrafts.putIfAbsent(
                'agent:$agent:$key',
                () => <String, dynamic>{},
              );
    late Map<String, dynamic> facts;
    Future<T> loading<T>(Future<T> Function() read) async {
      setState(() {
        _busy = true;
        _card = TaskCardSpec(
          title: '${tr('Tune for this PC')} · ${runtime['name']}',
          closable: false,
          child: const Center(child: CircularProgressIndicator()),
        );
      });
      try {
        return await read();
      } finally {
        if (mounted) {
          setState(() {
            _card = null;
            _busy = false;
          });
        }
      }
    }

    Future<Map<String, dynamic>> readBound() async {
      final setup = await _setupFacts(key, '${runtime['name']}', agent);
      final model = agent == null ? null : _boundModel(setup);
      if (agent != null && model == null) {
        throw StateError('unresolved binding');
      }
      if (comparison != null &&
          (model != comparison['model'] ||
              !await _comparisonCurrent(comparison))) {
        throw StateError('changed comparison');
      }
      if (agent != null && draft['_bound'] != model) {
        draft.clear();
        draft['_bound'] = model;
      }
      var data = await _readConfiguration(key, draft);
      if (model != null) {
        final names = (data['models'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => e['name']);
        if (!names.contains(model)) throw StateError('missing model');
        final global = (data['schema'] as List).first['scope'] == 'global';
        if (!global && data['model'] != model) {
          draft
            ..clear()
            ..['model'] = model
            ..['_bound'] = model;
          if (comparison != null) draft['profile'] = comparison['goal'];
          data = await _readConfiguration(key, draft);
          if (data['model'] != model) throw StateError('changed model');
        }
        data['testModel'] = model;
      }
      if (comparison != null && !draft.containsKey('values')) {
        final values = comparisonValues(comparison, data);
        if (values == null) throw StateError('comparison draft unavailable');
        draft['values'] = values;
        data['comparison'] = true;
      }
      data['setup'] = setup;
      return data;
    }

    Future<bool> reload() async {
      try {
        facts = await loading(readBound);
        return mounted;
      } catch (error) {
        if (mounted && (_backend?.isConnected ?? false)) {
          if (comparison != null) {
            _comparisonChanged();
          } else if (agent != null && error is StateError) {
            await _providerDiagnostics(runtime, agent: agent);
          } else {
            _actionFailed(error);
          }
        }
        return false;
      }
    }

    var lostBinding = false;
    Future<List<String>?> reviewSetup() async {
      final observed = await loading(
        () => _setupFacts(key, '${runtime['name']}', agent),
      );
      if (!mounted) return null;
      if (agent != null && _boundModel(observed) != draft['_bound']) {
        lostBinding = true;
        await _providerDiagnostics(runtime, agent: agent);
        return null;
      }
      final peers = (observed['shared'] as List? ?? const [])
          .whereType<String>();
      return [
        if (observed['unavailable'] == true)
          tr('Connection details unavailable. Refresh the map.'),
        if (peers.isNotEmpty)
          "${tr('Agents using this provider')} · ${peers.join(', ')}",
      ];
    }

    if (!await reload()) return;
    while (mounted) {
      Map<String, dynamic>? preview, options;
      String? undo;
      List<String>? tune;
      var tuneAsked = false;
      draft.remove('_reload');
      await _cardReview(
        '${tr('Tune for this PC')} · ${runtime['name']}',
        (yes, no) => PerformanceView(
          facts: facts,
          tr: tr,
          client: _client,
          draft: draft,
          onClose: no,
          onChange: (s, k, v) {},
          onApply: (p, o) async {
            preview = p;
            options = o;
            no();
            return false;
          },
          onUndo: (token) async {
            undo = token;
            no();
            return false;
          },
          onTune:
              comparison == null && _supportsModelTuning && key == 'llamacpp'
              ? (models) {
                  tune = models;
                  tuneAsked = true;
                  no();
                }
              : null,
        ),
      );
      if (!mounted) return;
      var refresh = false, preserveDraft = false;
      String? applyUndo;
      if (preview != null) {
        final notes = await reviewSetup();
        if (notes == null || !mounted) return;
        preview = {
          ...preview!,
          'notes': [...notes, ...?preview!['notes'] as List?],
        };
        final winner = comparison;
        refresh = await _connectionPreview(
          const {},
          method: 'models.config_preview',
          ready: preview,
          configuration: options,
          beforeApply: winner == null
              ? null
              : () async {
                  lostBinding = !await _comparisonCurrent(winner);
                  return !lostBinding;
                },
          onApplied: (undo) => applyUndo = undo,
        );
        // A cancelled preview can return to the same draft. A stale
        // comparison must leave review before displaying the warning.
        if (lostBinding) {
          _comparisonChanged();
          return;
        }
        if (refresh) comparison = null;
      } else if (undo != null) {
        refresh = await _undoConnection(token: undo);
      } else if (tuneAsked) {
        await _reviewAside(() async {
          preserveDraft = !await _measureAndTune(
            key,
            tune,
            draft['profile'] as String? ?? 'balanced',
            reviewSetup: reviewSetup,
          );
          return null;
        });
        if (lostBinding) return;
        refresh = true;
      } else {
        return;
      }
      if (!mounted || !(_backend?.isConnected ?? false)) return;
      if (refresh) {
        if (!preserveDraft) _configurationApplied(draft, undo: applyUndo);
        if (!await reload()) return;
      }
    }
  }

  /// The health report (health.report): the header's "!" while something
  /// needs fixing or there are tips; the smart cards list them.
  Map<String, dynamic>? _healthReport;
  int get _healthCount =>
      (_healthReport?['error'] as int? ?? 0) +
      (_healthReport?['warn'] as int? ?? 0) +
      _limitWarnings.length +
      (_healthReport?['hint'] as int? ?? 0) +
      _updates.length +
      _mcpUpdates.length +
      _addonHints.length +
      _foundHints.length;

  Timer? _limitsTimer;

  /// Newer versions of agents and local LLMs (updates.check, cached 6 h).
  List<Map<String, dynamic>> _updates = [];

  /// Settings › Daily AI checks (checks.mcp_*): the MCP server updates the
  /// agent for AI checks found on the web; asked at most once a day (the
  /// core decides), looked at every hour.
  Map<String, dynamic>? _mcpChecks;
  bool _mcpChecking = false;
  Timer? _mcpTimer;
  List<Map<String, dynamic>> get _mcpUpdates =>
      (_mcpChecks?['updates'] as List? ?? const [])
          .cast<Map<String, dynamic>>();

  /// The batteries of plan limits and today's costs in the agents' boxes
  /// (map.badges, every minute as the reference's COST_EVERY); in euros the
  /// day's rate is fetched once (costs.rate).
  Map<String, dynamic> _agentBadges = {};
  bool _rateAsked = false;

  /// The usage statistics box of working agents (map.usage, every two
  /// seconds while one works, as the reference's checks).
  Map<String, dynamic> _usageBoxes = {};
  int _usageBoxSize = 7;
  Timer? _usageTimer;
  bool _usageAsking = false;

  /// Network traffic of agents on the map (agents.traffic, polled while the
  /// map is shown; the core samples at most every 3 s).
  Map<String, dynamic> _agentTraffic = {};
  bool _trafficAsking = false;

  Future<void> _loadTraffic() async {
    if (_backend?.isConnected != true || _trafficAsking) return;
    if (!_tabDecided ||
        _mainTab == MainTab.projects ||
        !_showMap ||
        _showSettings ||
        _showGuide ||
        _showProviders ||
        _showConnections ||
        _visibleTerminal != null) {
      return;
    }
    _trafficAsking = true;
    try {
      final found = await _client.agentsTraffic();
      if (mounted) {
        final next =
            (found['agents'] as Map?)?.cast<String, dynamic>() ?? const {};
        if (!sameMapJson(_agentTraffic, next)) {
          setState(() => _agentTraffic = next);
        }
      }
    } catch (_) {
      // Shown at the next check.
    } finally {
      _trafficAsking = false;
    }
  }

  Future<void> _openAgentUsage(String command, String label) async {
    if (_busy) return;
    setState(() => _busy = true);
    Map<String, dynamic>? info;
    try {
      info = await _client.agentsDetails(command: command);
    } catch (_) {
      _actionFailed();
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    unawaited(_refreshUsage(command));
    await showDialog<void>(
      context: _navigator.currentContext!,
      builder: (context) => AlertDialog(
        title: Text('${tr('Usage')} · $label'),
        content: SizedBox(
          width: 680,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_backend != null)
                  CostCard(
                    command: command,
                    call: (method, params) => _backend!.call(method, params),
                    tr: tr,
                  ),
                AgentUsage(info: info!, tr: tr),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _loadUsageBoxes() async {
    if (_backend?.isConnected != true || _usageAsking) return;
    if (!_tabDecided || _mainTab == MainTab.projects) return;
    final activity = _graph?['activity'] as Map? ?? const {};
    final working = [
      for (final e in activity.entries)
        if ((e.value as Map?)?['working'] == true) '${e.key}',
    ];
    if (working.isEmpty) {
      if (_usageBoxes.isNotEmpty && mounted) setState(() => _usageBoxes = {});
      return;
    }
    _usageAsking = true;
    try {
      final found = await _client.mapUsage(commands: working);
      if (mounted) {
        setState(() {
          _usageBoxes = found['boxes'] as Map<String, dynamic>? ?? {};
          _usageBoxSize = found['size'] as int? ?? 7;
        });
      }
    } catch (_) {
      // Shown at the next check.
    } finally {
      _usageAsking = false;
    }
  }

  /// Running local LLMs: the GPU memory still free as a battery in their
  /// box (gpu.snapshot, read only: sysfs, their processes, their own APIs).
  Map<String, dynamic> _gpuBadges = {};

  Future<void> _loadGpu({bool retry = true}) async {
    if (_backend?.isConnected != true) return;
    try {
      final found = await _quietTask('gpu.snapshot', {});
      if (mounted) {
        setState(
          () => _gpuBadges = found['badges'] as Map<String, dynamic>? ?? {},
        );
        _notifyLive();
      }
    } catch (_) {
      // The core is often busy right after the start: once more soon, not
      // only at the next minute.
      if (retry) {
        await Future<void>.delayed(const Duration(seconds: 8));
        if (mounted) await _loadGpu(retry: false);
      }
    }
  }

  /// The batteries on the cards read the agents' usage records, which are old
  /// until refreshed: once at the start, one agent after the other. This asks
  /// each provider for its limits; no model runs, so no tokens are used.
  Future<void> _refreshAllUsage() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    await _sweepUsage();
    if (mounted) await _loadBadges();
  }

  /// Each agent whose usage record is due, one after the other: at the
  /// start and then from the minute timer, so the batteries stay current
  /// while the map is open without an agent's details (round 2 #15). In the
  /// background, one sweep at a time; true when a record was renewed.
  Future<bool> _sweepUsage() => _usage.sweep([
    for (final agent in _catalog)
      if (agent['installed'] == true && agent['desktop_client'] == null)
        agent['command'] as String,
  ], (command) async => mounted && await _askUsage(command));

  Future<void> _loadBadges() async {
    if (_backend?.isConnected != true) return;
    try {
      final found = await _client.mapBadges();
      if (!mounted) return;
      final badges = found['badges'] as Map<String, dynamic>;
      if (!sameMapJson(_agentBadges, badges)) {
        setState(() => _agentBadges = badges);
        _notifyLive();
      }
      if (found['rate_due'] == true && !_rateAsked) {
        _rateAsked = true;
        await _quietTask('costs.rate', {});
        await _loadBadges();
      }
    } catch (_) {
      // Shown next time.
    }
  }

  /// check_new_apps: programs with an MCP server and skill sets from apps
  /// on this PC (found.scan, read only and cached), and the hint for the new
  /// ones (found.hints).
  List<Map<String, dynamic>> _foundHints = [];
  bool _showFound = false;

  /// What Connections opens at once ('mcp', 'skills'): a map add card.
  String? _connectionsOpen;
  final _discoverKey = GlobalKey<DiscoverViewState>();
  bool _discoverFromConnections = false;

  void _openDiscover() {
    if (_keysBlocked ||
        (!_mapOnScreen && !_showConnections) ||
        _connectionsOpen == 'discover') {
      return;
    }
    _discoverFromConnections = _showConnections;
    _showFound = false;
    _connectionCommand = null;
    unawaited(_openAdd('discover'));
  }

  void _leaveDiscover() {
    if (_discoverKey.currentState?.backToResults() == true) return;
    setState(() {
      _connectionsOpen = null;
      if (!_discoverFromConnections) _showConnections = false;
    });
  }

  Widget _discover() => _viewHost(
    'Discover',
    DiscoverView(
      key: _discoverKey,
      onSetup: _openGuide,
      editorAgents: {
        for (final n in _graph?['nodes'] as List? ?? const [])
          if (n['acp_supported'] == true) n['id'] as String,
      },
      data: _connections,
      busy: _busy,
      tr: tr,
      run: _quietTask,
      call: (method, params) => _backend!.call(method, params),
      onAgent: (command) {
        _connectionsOpen = null;
        _selectAgent(command);
      },
      onFound: () => setState(() {
        _connectionsOpen = null;
        _showFound = true;
      }),
      onPreview: (params) => _connectionPreview(params),
      onAuthorPreview: (params) => _connectionPreview(params, author: true),
      onSkillPreview: (params) =>
          _connectionPreview(params, method: 'skills.web_preview'),
      onCatalogPreview: (params) =>
          _connectionPreview(params, method: 'mcp.option_preview'),
      onUndo: _connectionUndo == null
          ? null
          : () => _undoConnection(token: _connectionUndo!),
    ),
    _leaveDiscover,
  );

  Future<void> _lookForNewApps() async {
    try {
      await _quietTask('found.scan', {});
    } catch (_) {
      return; // Looked for again at the next start.
    }
    await _loadFoundHints();
  }

  Future<void> _loadFoundHints() async {
    if (_backend?.isConnected != true) return;
    try {
      final found = await _client.foundHints();
      if (mounted) {
        setState(
          () => _foundHints = (found['lines'] as List? ?? const [])
              .cast<Map<String, dynamic>>(),
        );
      }
    } catch (_) {
      // Shown next time.
    }
  }

  /// ai_popup.look_for_addons: add-ons whose agent or local LLM is on this
  /// PC but not on the map, and add-on updates ready (addons.hints).
  List<Map<String, dynamic>> _addonHints = [];

  Future<void> _loadAddonHints() async {
    if (_backend?.isConnected != true) return;
    try {
      final found = await _client.addonsHints();
      if (mounted) {
        setState(
          () => _addonHints = (found['lines'] as List? ?? const [])
              .cast<Map<String, dynamic>>(),
        );
      }
    } catch (_) {
      // Shown next time.
    }
  }

  /// The signed catalog in the background at start (cached; online only
  /// when looking for add-ons online is on), for the add-on hints only: the
  /// Add-ons list still waits for the user's own look. A catalog read makes
  /// new install previews in the core, so the user's look waits for this one.
  Future<void>? _quietCatalog;

  Future<void> _quietAddonCatalog() async {
    try {
      await _quietTask('addons.catalog', {});
    } catch (_) {
      // No hints: the Add-ons focus reads the catalog itself.
    }
    await _loadAddonHints();
  }

  /// update_all_addons: every add-on with a newer version, one after the
  /// other; one message says what happened.
  Future<void> _updateAllAddons(Map<String, dynamic> line) async {
    final all = (line['updates'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    if (all.isEmpty || _busy) return;
    // A running agent's own add-on waits; the others are updated.
    final locked = _lockedAddons;
    final updates = all.where((u) => !locked.containsKey(u['id'])).toList();
    if (updates.isEmpty) return _addonsLocked(all.first['id'] as String);
    final yes = await _cardReview(
      tr('Update all'),
      (yes, no) => TaskReview(
        title: Builder(
          builder: (context) => Text(
            tr('Update all'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final u in updates)
              ListTile(
                dense: true,
                leading: const Icon(Icons.extension),
                title: Text('${u['name']}'),
                subtitle: Text('${u['current']} → ${u['version']}'),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: no, child: Text(tr('Cancel'))),
          FilledButton(
            key: const ValueKey('addons-update-all'),
            onPressed: yes,
            child: Text(tr('Update all')),
          ),
        ],
      ),
    );
    if (!yes || !mounted) return;
    setState(() => _card = null);
    final done = <String>[], failed = <String>[];
    for (final u in updates) {
      final result = await _addonOperation('addons.install', {
        'preview': u['preview'],
      });
      if (!mounted) return;
      (result == null ? failed : done).add('${u['name']}');
    }
    if (_backend?.isConnected ?? false) await _reloadAddonCatalog();
    await _refresh();
    if (!mounted) return;
    final message = [
      if (done.isNotEmpty)
        tr('Add-ons updated: {0}').replaceAll('{0}', done.join(', ')),
      if (failed.isNotEmpty)
        tr('Not updated: {0}').replaceAll('{0}', failed.join('; ')),
    ].join(' · ');
    ScaffoldMessenger.of(
      _navigator.currentContext!,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkUpdates() async {
    try {
      final found = await _quietTask('updates.check', {});
      if (mounted) {
        setState(
          () => _updates = (found['updates'] as List? ?? const [])
              .cast<Map<String, dynamic>>(),
        );
      }
    } catch (_) {
      // Shown next time.
    }
  }

  /// A task from Ask AI: the prompt to read, then the agent in a terminal.
  Future<void> _smartTask(Map<String, dynamic> plan) async {
    final yes = await _review(
      () => showDialog<bool>(
        context: _navigator.currentContext!,
        builder: (context) => AlertDialog(
          title: Text(
            tr('Do it with {0}…').replaceAll('{0}', '${plan['name']}'),
          ),
          content: SizedBox(
            width: 760,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(plan['prompt'] as String),
                  const SizedBox(height: 12),
                  Text(
                    tr(
                      '{0} may pass your question on to other services (for example a cloud model); Maprisma cannot check this.',
                    ).replaceAll('{0}', '${plan['name']}'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Start')),
            ),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    try {
      _mapStale = true;
      _systemSession(await _client.systemHelpApply(preview: plan['preview']));
    } catch (_) {
      _actionFailed();
    }
  }

  /// A provider step from Ask AI: the app's own page, with its own review.
  void _smartProvider(
    String step,
    String key,
    String name, {
    Map<String, dynamic>? prefill,
  }) {
    final found = _updates.where((u) => u['key'] == key).firstOrNull;
    switch (step) {
      case 'install':
        unawaited(_installProgram('runtime', key));
      case 'update' when found != null:
        unawaited(_runUpdate(found));
      case 'start' || 'stop':
        unawaited(
          _mapRuntimeControl({
            'id': 'runtime:$key',
            'label': name,
            'status': step == 'stop' ? 'running' : 'stopped',
          }),
        );
      case 'provider_config':
        unawaited(() async {
          final runtime = await _localRuntime(key);
          if (runtime != null) {
            await _performance(
              Map<String, dynamic>.from(runtime),
              prefill: prefill,
            );
          } else {
            _actionFailed();
          }
        }());
      default:
        _actionFailed();
    }
  }

  /// A menu action from Ask AI (task 063d): the same menu the user would
  /// open, so its preview, rule check, review and Undo are the manual ones.
  void _smartMenu(Map<String, dynamic> c) {
    if (_mainTab == MainTab.projects) {
      unawaited(
        _toMapFirst().then((left) {
          if (left && mounted) _smartMenu(c);
        }),
      );
      return;
    }
    final key = '${c['key'] ?? ''}', model = c['model'] as String?;
    final addon = _addons.where((a) => a['id'] == key).firstOrNull;
    Future<void> catalog(String action) async {
      Map<String, dynamic>? entry() => (_addonEntries ?? [])
          .where(
            (e) =>
                e['id'] == key && e['action'] == action && e['preview'] != null,
          )
          .firstOrNull;
      if (entry() == null) await _loadAddonCatalog();
      final found = entry();
      if (!mounted) return;
      found == null ? _actionFailed() : await _installAddon(found);
    }

    switch ((c['area'], c['step'])) {
      case ('agents', 'key' || 'security'):
        unawaited(_agentAction(key, '${c['step']}'));
      case ('agents', 'start'):
        if (_desktopClient(key) case final String client) {
          unawaited(_launchClient(client, 'desktop'));
          return;
        }
        final projects = (_snapshot?['projects'] as Map?)?[key] as Map?;
        if (projects == null) {
          _selectAgent(key);
        } else {
          unawaited(
            _start({
              'command': key,
              'path': projects['default'],
              'outside': false,
            }),
          );
        }
      case ('agents', 'halt'):
        unawaited(_haltMapAgent(key));
      case ('agents', 'configure'):
        _guideAction(key, 'connections');
      case ('agents', 'details'):
        _selectAgent(key);
      case ('addons', 'details') when addon != null:
        unawaited(_addonMenu(_navigator.currentContext!, addon));
      case ('addons', 'on' || 'off') when addon != null:
        unawaited(_toggleAddon(key, c['step'] == 'on'));
      case ('addons', 'remove') when addon != null:
        unawaited(_removeAddon(addon));
      case ('addons', 'install' || 'update'):
        unawaited(catalog('${c['step']}'));
      case ('models', 'import'):
        unawaited(() async {
          final file = await PopupGuard.around(
            () => openFile(
              acceptedTypeGroups: [
                const XTypeGroup(label: 'GGUF', extensions: ['gguf']),
              ],
            ),
          );
          if (file == null || !mounted) return;
          await _providerOperation('model.import', {
            'key': key,
            'path': file.path,
          }, tr('Import model'));
        }());
      case ('models', 'load' || 'unload') when model != null:
        final step = c['step'] == 'load' ? 'Load' : 'Unload';
        unawaited(() async {
          // As the runtime's own Start and Stop on the map: one question.
          final yes = await _cardReview(
            tr(step),
            (confirm, cancel) => TaskReview(
              content: Text('${tr(step)} $model?'),
              actions: [
                TextButton(onPressed: cancel, child: Text(tr('Cancel'))),
                FilledButton(onPressed: confirm, child: Text(tr(step))),
              ],
            ),
          );
          if (!yes || !mounted) return;
          await _providerOperation(
            c['step'] == 'load' ? 'model.load' : 'model.unload',
            {'key': key, 'model': model},
            tr(step),
          );
        }());
      case ('models', 'choose'):
        unawaited(_setProviderModel('runtime:$key', model));
      case ('existing', _):
        unawaited(_openExisting());
      case ('mcp', _):
        setState(() {
          _showConnections = true;
          _showFound = true;
          _showProviders = false;
        });
        unawaited(_refresh());
      default:
        _actionFailed();
    }
  }

  /// Runs one step of an Ask AI `setup_connect` checklist through the app's
  /// normal reviewed flows and awaits completion before reconciliation.
  Future<bool> _runSmartSetupStep(Map<String, dynamic> step) async {
    final kind = '${step['kind'] ?? ''}';
    switch (kind) {
      case 'addon_install':
        final id = '${step['addon'] ?? ''}';
        Map<String, dynamic>? find() => (_addonEntries ?? [])
            .where(
              (e) =>
                  e['id'] == id &&
                  e['action'] == 'install' &&
                  e['preview'] != null,
            )
            .firstOrNull;
        // Refresh so cached catalog preview tokens (600 s TTL) never expire
        // before the user finishes reviewing earlier setup steps.
        await _loadAddonCatalog();
        final found = find();
        if (!mounted || found == null) {
          if (mounted) _actionFailed();
          return false;
        }
        return _installAddon(found, enableAfter: step['enable_after'] == true);
      case 'addon_enable':
        final id = '${step['addon'] ?? ''}';
        final name = '${step['name'] ?? id}';
        final label = '${step['title'] ?? ''}'.isNotEmpty
            ? '${step['title']}'
            : tr('Enable {0} add-on').replaceAll('{0}', name);
        final confirmed = await _cardReview(
          tr('Add-ons'),
          (yes, no) => TaskReview(
            title: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            content: Text(
              tr('Switch on'),
              style: const TextStyle(fontSize: 12),
            ),
            actions: [
              TextButton(onPressed: no, child: Text(tr('Cancel'))),
              FilledButton(onPressed: yes, child: Text(tr('Switch on'))),
            ],
          ),
        );
        if (!mounted || !confirmed) {
          if (mounted) setState(() => _card = null);
          return false;
        }
        await _toggleAddon(id, true);
        if (!mounted) return false;
        setState(() => _card = null);
        return _addons.any((a) => a['id'] == id && a['enabled'] == true);
      case 'agent_install':
        return _agentAction('${step['command']}', 'install');
      case 'provider_install':
        return _installProgram('runtime', '${step['key']}');
      case 'connect_provider':
        return _connectionPreview({
          'kind': 'provider',
          'command': '${step['command']}',
          'item': '${step['item']}',
          'remove': false,
          'model': '${step['model'] ?? ''}',
          'use_now': step['use_now'] == true,
        });
      case 'connect_cloud':
        return _agentAction('${step['command']}', 'login');
      default:
        if (mounted) _actionFailed();
        return false;
    }
  }

  /// Whether a provider box gets the Performance symbol: the providers list
  /// says so (read once in the background when the map shows first).
  bool _tunable(Map node) {
    final local = _providers['local'] as List? ?? const [];
    if (local.isEmpty && !_providersAsked) {
      _providersAsked = true;
      unawaited(_localRuntime(''));
    }
    final key = '${node['id']}'.replaceFirst('runtime:', '');
    return local.cast<Map>().any(
      (r) => r['key'] == key && r['configurable'] == true,
    );
  }

  bool _providersAsked = false;

  /// The box's Performance symbol: its own card, as on the Providers page.
  Future<void> _mapPerformance(Map node) async {
    final key = '${node['id']}'.replaceFirst('runtime:', '');
    final runtime = await _localRuntime(key);
    if (runtime == null) return _actionFailed();
    await _performance(Map<String, dynamic>.from(runtime));
  }

  /// A local LLM by key. The providers list is read only while its page is
  /// shown: from the map (Ask AI, the guide) it is read here first.
  Future<Map?> _localRuntime(String key) async {
    Map? find() => (_providers['local'] as List? ?? const [])
        .cast<Map>()
        .where((r) => r['key'] == key)
        .firstOrNull;
    final known = find();
    if (known != null) return known;
    try {
      final data = await _client.providersSnapshot();
      if (mounted) setState(() => _providers = data);
    } catch (_) {
      return null;
    }
    return find();
  }

  /// Update: its own command in a terminal, or the app's install review.
  Future<void> _runUpdate(Map<String, dynamic> update) async {
    if (update['page'] == true ||
        (update['command'] as List? ?? const []).isEmpty) {
      final kind = update['kind'] == 'runtime' ? 'runtime' : 'agent';
      final key = '${update['key']}';
      if (Platform.isLinux && kind == 'agent') {
        await _agentAction(key, 'update');
      } else {
        await _installProgram(
          kind,
          key,
          maintenance: Platform.isLinux ? 'update' : null,
        );
      }
      if (mounted) unawaited(_checkUpdates());
      return;
    }
    try {
      var done = await _client.updatesRun(key: update['key'] as String);
      if (done['started'] == false && done['running'] != null) {
        // The agent runs now: its program would be replaced under its feet.
        final yes = await showDialog<bool>(
          context: _navigator.currentContext!,
          builder: (context) => AlertDialog(
            title: Text(
              tr(
                '{0} is running right now.',
              ).replaceAll('{0}', '${update['name']}'),
            ),
            content: Text(
              tr(
                'An update replaces its program while it works: its sessions may stop or behave oddly, and some updaters refuse. Finish its work first, or update anyway.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel')),
              ),
              FilledButton(
                key: const ValueKey('update-anyway'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Update anyway')),
              ),
            ],
          ),
        );
        if (yes != true) return;
        done = await _client.updatesRun(
          key: update['key'] as String,
          runningOk: true,
        );
      }
      if (done['started'] != true) return;
      if (mounted) {
        setState(
          () => _updates = [
            for (final u in _updates)
              if (u['key'] != update['key']) u,
          ],
        );
      }
    } catch (_) {
      _actionFailed();
    }
  }

  /// The daily check (force: Settings' Check now, also while it is off):
  /// minutes in the background when the agent is asked, else the kept answer.
  Future<void> _checkMcp({bool force = false}) async {
    if (_mcpChecking || _backend == null) return;
    setState(() => _mcpChecking = true);
    try {
      final started = await _client.checksMcpCheck(force: force);
      final snapshot = started['snapshot'] is Map
          ? started['snapshot'] as Map<String, dynamic>
          : await _awaitTask('checks.mcp_check', started);
      if (mounted) setState(() => _mcpChecks = snapshot);
    } catch (_) {
      if (force) _actionFailed();
    } finally {
      if (mounted) setState(() => _mcpChecking = false);
    }
  }

  /// An MCP server update's buttons: its release page, "Do it with …" (the
  /// task reviewed first, then in a terminal tab here), or Use it… when the
  /// newer version is already on this PC (the map's own update).
  Future<void> _mcpUpdateAction(
    Map<String, dynamic> update,
    String action,
  ) async {
    try {
      if (action == 'release') {
        final done = await _client.checksMcpRelease(
          name: update['name'] as String,
        );
        if (done['opened'] != true) _actionFailed();
        return;
      }
      if (action == 'use') {
        setState(() {
          _showConnections = true;
          _showFound = true;
          _showProviders = false;
        });
        return;
      }
      final plan = await _client.checksMcpTask(name: update['name'] as String);
      if (!mounted) return;
      await _reviewedUpdateTask('${update['name']}', plan);
    } catch (_) {
      _actionFailed();
    }
  }

  /// An update as a task for an agent (MCP's "Do it with …", task 068's
  /// Update with AI…): its prompt to read, then the agent in a terminal tab.
  Future<void> _reviewedUpdateTask(String name, Map plan) async {
    final yes = await _review(
      () => showDialog<bool>(
        context: _navigator.currentContext!,
        builder: (context) => AlertDialog(
          title: Text(
            '${tr('Update {0}').replaceAll('{0}', name)} · ${plan['name']}',
          ),
          content: SizedBox(
            width: 760,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(plan['prompt'] as String),
                  const SizedBox(height: 12),
                  Text(
                    tr(
                      '{0} may pass your question on to other services (for example a cloud model); Maprisma cannot check this.',
                    ).replaceAll('{0}', '${plan['name']}'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Continue')),
            ),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    _mapStale = true;
    _systemSession(await _client.systemHelpApply(preview: plan['preview']));
  }

  /// Update with AI… on an agent's or local LLM's box (updates.task).
  Future<void> _aiUpdate(Map<String, dynamic> update) async {
    try {
      final plan = await _client.updatesTask(key: update['key'] as String);
      if (!mounted) return;
      await _reviewedUpdateTask('${update['name']}', plan);
    } catch (_) {
      _actionFailed();
    }
  }

  /// The map boxes with a newer version (task 068): node id → what is
  /// newer, for the box's ↑ badge and its menu (MapEditor.onUpdate).
  Map<String, List<Map<String, dynamic>>> get _updateBadges {
    final ai = _mcpChecks?['task_agent'] != null;
    final out = <String, List<Map<String, dynamic>>>{};
    void add(String id, Map<String, dynamic> badge) =>
        (out[id] ??= []).add(badge);
    for (final u in _updates) {
      add('${u['kind'] == 'runtime' ? 'runtime' : 'agent'}:${u['key']}', {
        'kind': 'program',
        'version': '${u['available']}',
        'ai': ai,
      });
    }
    for (final u in _mcpUpdates) {
      add('mcp:${u['name']}', {
        'kind': 'mcp',
        'version': '${u['latest']}',
        'ai': ai,
        'on_pc': u['on_pc'] == true,
      });
    }
    for (final e in _addonEntries ?? const <Map<String, dynamic>>[]) {
      if (e['action'] != 'update' || e['preview'] == null) continue;
      final item = _addons.where((a) => a['id'] == e['id']).firstOrNull;
      for (final name in (item?['provides'] as List? ?? const [])) {
        for (final id in ['agent:$name', 'runtime:$name']) {
          add(id, {'kind': 'addon', 'version': '${e['version']}'});
        }
      }
    }
    return out;
  }

  /// A box's update item (task 068).
  void _mapUpdate(Map<String, dynamic> node, String action) {
    if (_busy) return;
    final id = '${node['id']}';
    final key = id.split(':').skip(1).join(':');
    if (action == 'update_addon') {
      final item = _addons
          .where((a) => (a['provides'] as List? ?? []).contains(key))
          .firstOrNull;
      final entry = (_addonEntries ?? [])
          .where(
            (e) =>
                e['id'] == item?['id'] &&
                e['action'] == 'update' &&
                e['preview'] != null,
          )
          .firstOrNull;
      if (entry != null) unawaited(_installAddon(entry));
      return;
    }
    if (id.startsWith('mcp:')) {
      final update = _mcpUpdates.where((u) => u['name'] == key).firstOrNull;
      if (update == null) return;
      unawaited(
        _mcpUpdateAction(update, action == 'update_use' ? 'use' : 'task'),
      );
      return;
    }
    final update = _updates.where((u) => u['key'] == key).firstOrNull;
    if (update == null) return;
    unawaited(action == 'update_ai' ? _aiUpdate(update) : _runUpdate(update));
  }

  /// Settings › Recent changes (changes.history / changes.undo).
  List<Map<String, dynamic>>? _changes;

  Future<void> _loadChanges() async {
    try {
      final found = await _client.changesHistory();
      if (mounted) {
        setState(
          () => _changes = (found['changes'] as List)
              .cast<Map<String, dynamic>>(),
        );
      }
    } catch (_) {
      // The section stays away.
    }
  }

  Future<void> _undoChange(String id) async {
    setState(() => _busy = true);
    try {
      final done = await _client.changesUndo(id: id);
      _mapStale = true;
      final restored = (done['restored'] as List).cast<String>();
      ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
        SnackBar(
          content: Text(
            restored.isEmpty
                ? tr(
                    'Nothing was put back: the files were changed again since.',
                  )
                : tr('Put back: {0}').replaceAll('{0}', restored.join(', ')),
          ),
        ),
      );
      await _loadChanges();
      await _refresh();
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Omarchy's usage records (agents.usage_refresh): when an agent's details
  /// show and its record is stale, Omarchy is asked in the background (at
  /// most every ten minutes per agent), then the details read again.
  final _usage = UsageSweep();

  Future<void> _refreshUsage(String command) async {
    if (_desktopClient(command) != null) return;
    if (_usage.take(command)) await _askUsage(command);
  }

  /// True when the record was renewed.
  Future<bool> _askUsage(String command) async {
    try {
      final started = await _client.agentsUsageRefresh(command: command);
      if (started['task'] is! String) return false;
      final done = await _awaitTask('agents.usage_refresh', started);
      if (done['ok'] != true) return false;
      if (!mounted || _selected != command) return true;
      final info = await _client.agentsDetails(command: command);
      if (mounted && _selected == command) setState(() => _agentInfo = info);
      return true;
    } catch (_) {
      return false; // The record stays as it was.
    }
  }

  Future<void> _toggleSettings() async {
    if (!await _leavePages()) return;
    setState(() {
      _card = null;
      _browser = null;
      _guideReturn = false; // chosen from the menu
      _settingsSection = null;
      _showSettings = !_showSettings;
      if (_showSettings && _shortName == null) _loadShortName();
      if (_showSettings) unawaited(_loadHelpers());
      if (_showSettings) _loadChanges();
      _showConnections = false;
      _showProviders = false;
      _showGuide = false;
      _visibleTerminal = null;
    });
  }

  Future<void> _openSettingsSection(String section) async {
    if (!await _leavePages()) return;
    setState(() {
      _card = null;
      _browser = null;
      _guideReturn = false;
      _settingsSection = section;
      _showSettings = true;
      if (_shortName == null) _loadShortName();
      unawaited(_loadHelpers());
      _loadChanges();
      _showConnections = false;
      _showProviders = false;
      _showGuide = false;
      _visibleTerminal = null;
    });
  }

  /// Esc / Backspace (the manual's keyboard shortcuts): back from a page to
  /// the map. Text fields, dialogs, cards and terminals keep these keys:
  /// they handle them before they reach the app.
  bool get _canGoBack =>
      // The open project goes back to the board (task 088).
      (_showProjectCenter &&
          !_navigationBlocked &&
          _card == null &&
          _visibleTerminal == null &&
          (_projectCenterKey.currentState?.projectOpen ?? false)) ||
      !_navigationBlocked &&
          _card == null &&
          _browser == null &&
          _visibleTerminal == null &&
          (_pageOpen ||
              _focusCategory != null ||
              !_showMap ||
              (_mapOnScreen && _inspected != null));

  bool get _pageOpen =>
      _showReports ||
      _showSettings ||
      _showProviders ||
      _showConnections ||
      _showGuide;

  /// Esc on the main page in popup mode closes the popup (Backspace never).
  /// Esc on the main page with nothing open closes the window (the
  /// maprisma-layout rule): a popup hides, a window closes as its close button
  /// does (asking first while agents run).
  bool get _canCloseTopLevel =>
      !_navigationBlocked &&
      _card == null &&
      _browser == null &&
      _visibleTerminal == null;

  void _backOrClose() {
    final focused = FocusManager.instance.primaryFocus?.context;
    final inField =
        focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null);
    // An open project: Esc leaves a text field first, then the project.
    final projectOpen =
        _showProjectCenter &&
        (_projectCenterKey.currentState?.projectOpen ?? false);
    if (_canGoBack && !(projectOpen && inField)) return _goBack();
    // Esc in a text field leaves the field first; the next Esc closes.
    if (inField) {
      // Back to the window's own node, where the next Esc arrives.
      _pageFocus.requestFocus();
      return;
    }
    unawaited(_popup ? windowManager.hide() : windowManager.close());
  }

  /// Whatever hides the guide (Esc, the menu, a step's page) stops its
  /// running check: its answer is not wanted, and opening the guide again
  /// checks anew.
  ///
  /// A pending return to the guide belongs to the screen the guide opened (and
  /// agent details opened from its group page): on any other screen it ends.
  /// Checked a frame later, so a page's Back that passes the map on its way to
  /// the guide still returns.
  @override
  void setState(VoidCallback fn) {
    final guideShown = _showGuide;
    super.setState(() {
      fn();
      _followMapDestination();
    });
    if (guideShown && !_showGuide && _guide.loading) _guide.cancelPending();
    if (!_guideReturn) {
      _guideFrom = null;
      return;
    }
    final screen = _guideScreenNow;
    if (screen == 'guide') return;
    _guideFrom ??= screen;
    if (!_guideScreen(screen)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _guideReturn && !_guideScreen(_guideScreenNow)) {
          _guideReturn = false;
          _guideFrom = null;
        }
      });
    }
  }

  /// An action the user chose from a use case or a problem, not a guide step:
  /// the page it opens (even the one the guide opened) no longer returns to the
  /// guide.
  void _chosenAction(List<String> action) {
    _guideReturn = false;
    _guideFrom = null;
    _healthAction(action);
  }

  /// The screen a guide step opened, which returns to the guide when left.
  String? _guideFrom;

  bool _guideScreen(String screen) =>
      screen == 'guide' ||
      screen == _guideFrom ||
      screen == 'details' && (_guideFrom?.startsWith('group:') ?? false);

  String get _guideScreenNow {
    if (_showGuide) return 'guide';
    if (_showProjectCenter) return 'ai-project-center';
    if (_showReports) return 'reports';
    if (_showSettings) return 'settings';
    if (_showProviders) return 'providers';
    if (_showConnections) return 'connections';
    if (_visibleTerminal != null) return 'terminal';
    if (!_showMap) return _selected != null ? 'details' : 'agents';
    if (_focusCategory != null) return 'group:$_focusCategory';
    return 'map';
  }

  /// A page back to what lay under it; an agent's details or the list back
  /// to the map, the main page.
  void _goBack() {
    if (_mapOnScreen && _inspected != null) return _dismissInspector();
    if (_showConnections && _connectionsOpen == 'discover') {
      return _leaveDiscover();
    }
    final page = _projectCenterKey.currentState;
    if (_showProjectCenter && (page?.projectOpen ?? false)) {
      unawaited(_backToBoard());
      return;
    }
    if (_showReports) {
      unawaited(_leaveReports());
      return;
    }
    // Only a group page on screen; agent details opened from one go back to it.
    if (!_pageOpen && _showMap && _focusCategory != null) {
      _closeGroupFocus();
      return;
    }
    if (_showSettings) return _backFromSettings();
    if (_showGuide) return _leaveGuide();
    // Agent details over a group page: back to that page (and from there to
    // the guide, if the guide opened it).
    final toGroup = !_pageOpen && !_showMap && _focusCategory != null;
    setState(() {
      if (!_pageOpen) {
        _selected = null;
        _showMap = true;
      }
      _showSettings = false;
      _showProviders = false;
      _showConnections = false;
      _showGuide = false;
    });
    if (!toGroup) _backToGuideIfFromIt();
  }

  /// Ctrl+Plus / Ctrl+Minus / Ctrl+0: the map in view zoomed in, out, or fit
  /// all selected columns and cards in the viewport.
  void _zoom(double factor) => zoomMap(_aiTransform, factor);

  Future<void> _checkHealth() async {
    try {
      final report = await _quietTask('health.report', {});
      if (mounted) setState(() => _healthReport = report);
    } catch (_) {
      // No "!": the rest of the app is unaffected.
    }
  }

  int _smartStatusSeq = 0;
  int _askPromptSeq = 0;
  bool _askOpen = false;
  bool _returnToQuestion = false;
  String? _sessionHelper;

  // Keep the central composer mounted while the user configures a helper.
  // Close the overlay so the settings page can receive keyboard shortcuts.
  Future<void> _helperSettings() async {
    setState(() => _askOpen = false);
    await _openSettingsSection('helper');
    if (!mounted) return;
    if (_showSettings && _settingsSection == 'helper') {
      _returnToQuestion = true;
      unawaited(_checkAskHelpers());
    } else if (!_closing && !_departing) {
      _openAskAi();
    }
  }

  void _backFromSettings() {
    final resume = _returnToQuestion && _settingsSection == 'helper';
    setState(() {
      _showSettings = false;
      _settingsSection = null;
      _returnToQuestion = false;
    });
    if (resume) _openAskAi();
  }

  Future<void> _setUpQuestionHelper() async {
    if (!await _leaveProjects() || !mounted || _closing || _departing) {
      if (mounted && !_closing && !_departing) _openAskAi();
      return;
    }
    await _openGuide(fromQuestion: true);
  }

  String? _askInitialPrompt;
  String _askColumn = 'agents';

  /// Warnings of the GUI's own: agents with little left of their limits
  /// (map.badges' yellow or red, not stale); the core's report has none.
  List<Map<String, dynamic>> get _limitWarnings => [
    for (final MapEntry(:key, :value) in _agentBadges.entries)
      if (value is Map &&
          (value['colour'] == 'yellow' || value['colour'] == 'red') &&
          value['stale'] != true)
        {
          'level': 'warn',
          'column': 'agents',
          'title': tr('{0}: little left of its limits').replaceAll(
            '{0}',
            _catalog.where((a) => a['command'] == key).firstOrNull?['name']
                    as String? ??
                key,
          ),
          'text': '${value['tip'] ?? ''}',
          'action': ['details', key],
        },
  ];

  SmartStatusData get _smartStatusData => SmartStatusData(
    report: _healthReport,
    findings: _limitWarnings,
    updates: _updates,
    addonHints: [..._foundHints, ..._addonHints],
    mcpUpdates: _mcpUpdates,
    mcpTaskAgent: _mcpChecks?['task_agent'] as String?,
    onAction: (action) {
      if (action.first == 'firstagent') {
        unawaited(_setUpQuestionHelper());
      } else {
        _chosenAction(action);
      }
    },
    onUpdate: _runUpdate,
    onAddonHint: (line, action) {
      switch (action) {
        case 'update_all':
          _updateAllAddons(line);
        case 'mcp' || 'skills':
          setState(() {
            _showConnections = true;
            _showFound = true;
            _showProviders = false;
          });
        default:
          final cat = mapSmartColumns.indexWhere((c) => c.$1 == line['column']);
          setState(() => _focusCategory = cat < 0 ? 1 : cat);
      }
    },
    onMcpUpdate: _mcpUpdateAction,
    onCheckAgain: () async {
      await Future.wait([_checkHealth(), _checkUpdates(), _checkMcp()]);
    },
  );

  List<String>? _neededLayersForColumn(String targetCol) {
    final colIndex = mapSmartColumns.indexWhere((c) => c.$1 == targetCol);
    final rawLayers = (_snapshot?['settings'] as Map?)?['map_layers'] as List?;
    if (colIndex >= 0 && rawLayers != null) {
      const needs = {0: 1, 3: 2};
      final current = rawLayers.cast<String>();
      final needed = <String>[
        ...mapColumnLayers[colIndex],
        if (needs[colIndex] case final other?) ...mapColumnLayers[other],
      ];
      if (needed.any((l) => !current.contains(l))) {
        return {...current, ...needed}.toList();
      }
    }
    return null;
  }

  Future<void> _openProblems([String? column]) async {
    if (_busy || !await _toMapFirst() || !mounted) return;
    final targetCol = column ?? _smartStatusData.firstConcernedColumn;
    final updatedLayers = _neededLayersForColumn(targetCol);
    setState(() {
      _guideReturn = false; // a page of its own, not a guide step
      _card = null;
      _browser = null;
      _focusCategory = null;
      _showMap = true;
      _showGuide = false;
      _showSettings = false;
      _showProviders = false;
      _showConnections = false;
      _visibleTerminal = null;
      if (updatedLayers != null && _snapshot?['settings'] is Map) {
        (_snapshot!['settings'] as Map)['map_layers'] = updatedLayers;
      }
      _askColumn = targetCol;
      _smartStatusSeq++;
      _askOpen = true;
    });
    if (updatedLayers != null) {
      unawaited(_updateSettings({'map_layers': updatedLayers}));
    }
    _scanIfDeferred();
  }

  int _helperCheck = 0;
  bool _checkingAskHelpers = false, _askHelpersFailed = false;
  Future<void> _checkAskHelpers() async {
    final client = _maybeClient;
    if (client == null) return;
    final check = ++_helperCheck;
    setState(() {
      _checkingAskHelpers = true;
      _askHelpersFailed = false;
    });
    try {
      final result = await client.mapSmartHelpers();
      final helpers = (result['helpers'] as List).cast<Map<String, dynamic>>();
      if (mounted && check == _helperCheck) {
        setState(() => _smartHelpers = helpers);
      }
    } catch (_) {
      if (mounted && check == _helperCheck) {
        setState(() => _askHelpersFailed = true);
      }
    } finally {
      if (mounted && check == _helperCheck) {
        setState(() => _checkingAskHelpers = false);
      }
    }
  }

  void _openAskAi([String? column, String? initialPrompt]) {
    if (_busy) return;
    if (_showReports) {
      unawaited(
        _toMapFirst().then((left) {
          if (left && mounted && !_showReports) {
            _openAskAi(column, initialPrompt);
            _scanIfDeferred();
          }
        }),
      );
      return;
    }
    // A question needs no project data and is not a departure. Retain the
    // editor and its keyboard, including drafts that have never been saved.
    if (_showProjectCenter) {
      if (_pageOccupied()) return;
      _projectFocus = _projectKeyboard();
    }
    _returnToQuestion = false;
    final targetCol = column ?? _askColumn;
    setState(() {
      _guideReturn = false; // a page of its own, not a guide step
      _card = null;
      _browser = null;
      _focusCategory = null;
      _showMap = true;
      _showGuide = false;
      _showSettings = false;
      _showProviders = false;
      _showConnections = false;
      _visibleTerminal = null;
      _askColumn = targetCol;
      _askInitialPrompt = initialPrompt;
      _askPromptSeq++;
      _askOpen = true;
    });
    unawaited(_checkAskHelpers());
  }

  void _onSmartApplied(Map<String, dynamic> result) {
    if (result['session'] != null) {
      final terminal = AgentTerminal(
        _backend!,
        result['session'] as String,
        result['command'] as String,
        result['path'] as String,
        tr: tr,
      );
      setState(() {
        _terminals.add(_track(terminal));
        _visibleTerminal = terminal;
      });
    }
    if (result['move_undo'] is String) {
      setState(() => _moveUndo = result['move_undo'] as String);
      unawaited(_refreshSystem(false, quiet: true));
    }
    if (result['undo'] is String) {
      _connectionUndo = result['undo'] as String;
      _appliedMessage(result['undo'] as String, _choiceWarning(result));
    }
    // The map first: the slots read it.
    unawaited(result['models_left'] == true ? _modelsLeft(result) : _refresh());
  }

  /// ai_popup.health_action: each finding opens where it is fixed.
  void _healthAction(List<String> action) {
    switch (action.first) {
      case 'details':
        _selectAgent(action[1]);
      case 'firstagent':
        _openGuide();
      case 'install':
        _installProgram('runtime', action[1]);
      case 'runtime' || 'models':
        setState(() {
          _showProviders = true;
          _showConnections = false;
        });
        unawaited(_refresh());
      case 'addmcp' || 'addskills':
        setState(() {
          _showConnections = true;
          _showFound = true;
          _showProviders = false;
        });
        unawaited(_refresh());
      default:
        setState(() {
          _showMap = true;
          _showConnections = false;
          _showProviders = false;
        });
    }
  }

  List<Map<String, dynamic>> get _uses =>
      (_healthReport?['uses'] as List? ?? const [])
          .cast<Map<String, dynamic>>();

  /// Help's use cases: the welcome page's, also after it has gone.
  Future<void> _openUses() async {
    await _cardReview(
      tr('What you can do with it'),
      (yes, no) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: UseCaseCards(
                uses: _uses,
                tr: tr,
                onAction: (action) {
                  _cancelReview?.call();
                  // Help can open over these; they would hide the way there.
                  setState(() {
                    _browser = null;
                    _showGuide = false;
                    _visibleTerminal = null;
                  });
                  _chosenAction(action);
                },
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: no, child: Text(tr('Close'))),
          ),
        ],
      ),
    );
  }

  /// Help (F1): the user manual and where to start.
  Future<void> _openHelp() async {
    if (_busy || _keysBlocked || _closing || _helpOpening) return;
    // A departure under way (its question or its save, also one the page
    // started itself, such as choosing another project), or the page busy
    // with a step or one of its own questions: Help waits for it.
    final page = _projectCenterKey.currentState;
    if (_departing ||
        (page?.leaving ?? false) ||
        (_showProjectCenter && (page?.busy ?? false))) {
      if ((page?.busy ?? false) && !(page?.confirming ?? false)) {
        _waitForStep();
      }
      return;
    }
    _helpOpening = true;
    var manual = false;
    try {
      try {
        manual = (await _client.helpSnapshot())['manual'] == true;
      } catch (_) {
        // Shown without the manual.
      }
      // The guard right before Help shows: edits made during the lookup
      // are asked about too.
      // Something else may own the window by now (a task, Ask AI, a
      // terminal, closing): then Help does not open over it.
      bool taken() => !mounted || _busy || _keysBlocked || _closing;
      if (taken() || !await _leavePages() || taken()) return;
    } finally {
      _helpOpening = false;
    }
    VoidCallback after(void Function() open) => () {
      _cancelReview?.call();
      open();
    };
    await _cardReview(
      tr('Help'),
      (yes, no) => HelpView(
        manual: manual,
        tr: tr,
        onOpenManual: () async =>
            (await _client.helpOpenManual())['opened'] == true,
        tabs: [
          ('Your first agent', Icons.rocket_launch_outlined, after(_openGuide)),
          if (_uses.isNotEmpty)
            (
              'What you can do with it',
              Icons.lightbulb_outline,
              after(_openUses),
            ),
          (
            'Agents',
            Icons.list,
            after(
              () => setState(() {
                _guideReturn = false;
                _showMap = false;
                // The agent list replaces an add-on group page: no hidden group
                // focus left for the first Esc to clear without visible effect.
                _focusCategory = null;
                _showConnections = false;
                _showSettings = false;
                _showGuide = false;
                _showProviders = false;
                _visibleTerminal = null;
              }),
            ),
          ),
          (
            'Providers and models',
            Icons.memory_outlined,
            after(() {
              setState(() {
                _guideReturn = false;
                _showProviders = true;
                _showConnections = false;
                _showGuide = false;
                _showSettings = false;
                _visibleTerminal = null;
              });
              _refresh();
            }),
          ),
          (
            'Connections',
            Icons.account_tree_outlined,
            after(() {
              setState(() {
                _connectionCommand = null;
                _guideReturn = false;
                _showConnections = true;
                _showProviders = false;
                _showGuide = false;
                _showSettings = false;
                _visibleTerminal = null;
              });
              _refresh();
            }),
          ),
        ],
        onUsage: () => _client.usageSnapshot(),
        starts: [
          ('Find existing AI', Icons.manage_search, after(_openExisting)),
        ],
        onClose: no,
      ),
    );
  }

  /// Downloads a previous run left unfinished (jobs.list), shown in a
  /// banner until each is continued or discarded.
  List<Map<String, dynamic>> _interrupted = [];

  Future<void> _loadJobs() async {
    try {
      final reply = await _client.jobsList();
      if (!mounted) return;
      _interrupted = [
        for (final job in (reply['jobs'] as List).cast<Map<String, dynamic>>())
          if (job['state'] == 'interrupted') job,
      ];
      _showJobs();
    } catch (_) {
      // Nothing to continue.
    }
  }

  void _showJobs() {
    final messenger = ScaffoldMessenger.of(_navigator.currentContext!);
    messenger.clearMaterialBanners();
    if (_interrupted.isEmpty) return;
    messenger.showMaterialBanner(
      MaterialBanner(
        key: const ValueKey('interrupted-jobs'),
        leading: const Icon(Icons.download),
        content: InterruptedJobs(
          jobs: _interrupted,
          busy: _busy,
          tr: tr,
          onContinue: _continueJob,
          onDiscard: _discardJob,
        ),
        actions: [
          TextButton(
            onPressed: messenger.clearMaterialBanners,
            child: Text(tr('Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _discardJob(Map<String, dynamic> job) async {
    final yes = await showDialog<bool>(
      context: _navigator.currentContext!,
      builder: (context) => AlertDialog(
        title: Text(tr('Discard interrupted download?')),
        content: Text(tr('This deletes the partial download data.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('confirm-discard-job'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Discard')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await _client.jobsDiscard(id: job['id']);
    } catch (_) {
      _actionFailed();
    }
    _interrupted = [
      for (final j in _interrupted)
        if (j['id'] != job['id']) j,
    ];
    if (mounted) _showJobs();
  }

  Future<void> _continueJob(Map<String, dynamic> job) async {
    if (_busy) return;
    _interrupted = [
      for (final j in _interrupted)
        if (j['id'] != job['id']) j,
    ];
    _showJobs();
    setState(() {
      _taskActive = true;
      _busy = true;
    });
    try {
      final started = await _client.jobsContinue(id: job['id']);
      if (!mounted) return;
      final done = await _runTask(
        operation: job['kind'] == 'pull' ? 'models.pull' : 'models.download',
        existingTask: started['task'] as String,
        title: '${job['title']}',
      );
      // A finished llama.cpp download is measured for this card (task 029;
      // models.tuning lists only llama.cpp models, so another runtime's
      // download finds nothing to measure).
      if (done != null && job['kind'] != 'pull') _tuneAfterBusy = true;
      await _refresh();
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) {
        setState(() {
          _taskActive = false;
          _busy = false;
        });
      }
      if (_tuneAfterBusy && mounted) {
        _tuneAfterBusy = false;
        unawaited(_tuneUntuned());
      }
    }
  }

  /// A service task started and waited for without a task card (the view
  /// that asked shows its own progress).
  // The guide check's core task: one that timed out or was left is cancelled,
  // so a hung check does not keep polling or hold one of the core's task slots.
  int _guideReadRun = 0;
  String? _guideTask;

  Future<Map<String, dynamic>> _readGuide() async {
    final run = ++_guideReadRun;
    final started = await _client.guideSnapshot();
    final task = started['task'];
    if (task is String && run != _guideReadRun) {
      unawaited(_cancelTask(task));
      throw StateError('guide.snapshot left');
    }
    if (task is String) _guideTask = task;
    try {
      return await _awaitTask(
        'guide.snapshot',
        started,
        stopped: () => run != _guideReadRun,
      );
    } catch (_) {
      // A failed or timed-out status call ends the poll, not the core task.
      // (A task abandoned already was cancelled then.)
      if (task is String && _guideTask == task) unawaited(_cancelTask(task));
      rethrow;
    } finally {
      if (_guideTask == task) _guideTask = null;
    }
  }

  void _abandonGuideRead() {
    _guideReadRun++;
    final task = _guideTask;
    _guideTask = null;
    if (task != null) unawaited(_cancelTask(task));
  }

  Future<void> _cancelTask(String task) =>
      _client.tasksCancel(task: task).then((_) {}, onError: (_) {});

  /// The guide's own Refresh: a new check that keeps a failed choice and its
  /// Retry (opening the guide again starts over).
  Future<void> _refreshGuide() async {
    if (!mounted || _busy || _guide.loading) return;
    await _guide.refresh();
  }

  Future<Map<String, dynamic>> _quietTask(
    String method,
    Map<String, dynamic> params,
  ) async => _awaitTask(method, await _backend!.call(method, params));

  Future<Map<String, dynamic>> _awaitTask(
    String method,
    Map<String, dynamic> started, {
    bool Function()? stopped,
  }) async {
    if (started['task'] is! String) throw StateError('$method started no task');
    while (true) {
      final status = await _client.tasksStatus(task: started['task'] as String);
      if (status['state'] == 'done') {
        return status['result'] as Map<String, dynamic>;
      }
      if (status['state'] != 'running' || !mounted) {
        throw StateError('$method failed');
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // Left or replaced: stop polling even if the cancel did not get through.
      if (stopped?.call() ?? false) throw StateError('$method left');
    }
  }

  Future<void> _refreshSystem(bool search, {bool quiet = false}) async {
    if (_systemRefreshing) return;
    setState(() => _systemRefreshing = true);
    try {
      Map<String, dynamic>? result;
      if (quiet) {
        final started = await _client.systemRefresh(search: search);
        while (mounted) {
          final status = await _client.tasksStatus(
            task: started['task'] as String,
          );
          if (status['state'] == 'done') {
            result = status['result'] as Map<String, dynamic>;
            break;
          }
          if (status['state'] != 'running') {
            throw StateError('System refresh failed');
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      } else {
        result = await _addonOperation('system.refresh', {'search': search});
      }
      if (result != null && mounted) setState(() => _system = result!);
    } catch (_) {
      if (mounted && !quiet) _actionFailed();
    } finally {
      if (mounted) setState(() => _systemRefreshing = false);
    }
  }

  /// Looks through this PC for AI programs and folders; what it finds comes
  /// to the map.
  Future<void> _openExisting() async {
    if (!mounted) return;
    _guideReturn = false;
    setState(() {
      _card = null;
      _browser = null;
      _showMap = true;
      _showGuide = false;
      _showConnections = false;
      _showProviders = false;
      _showSettings = false;
      _visibleTerminal = null;
    });
    await _refreshSystem(true);
    if (!mounted) return;
    await _refresh();
    if (mounted && _system['search_done'] == true) await _openFound();
  }

  Future<void> _openFound() async {
    await _cardReview(
      tr('What we found'),
      (yes, no) => FoundOnPcView(
        nodes: (_system['nodes'] as List? ?? const [])
            .cast<Map<String, dynamic>>(),
        tr: tr,
        onReconnect: (source, target) => unawaited(_reconnect(source, target)),
        onClose: no,
      ),
    );
  }

  /// A found local LLM or model folder comes to the map, after its preview.
  /// What we found stays open until the preview is applied.
  Future<void> _reconnect(
    Map<String, dynamic> source,
    Map<String, dynamic>? target,
  ) async {
    if (_reconnecting) return;
    _reconnecting = true;
    try {
      final plan = await _client.existingPreview(
        found: source['found'],
        models: target?['found'],
      );
      if (!mounted ||
          !await confirmExisting(_navigator.currentContext!, plan, tr)) {
        return;
      }
      _cancelReview?.call();
      final result = await _addonOperation('existing.apply', {
        'plan': plan['plan'],
      });
      if (result == null || !mounted) return;
      await _reloadSystem();
      await _refreshSystem(false, quiet: true);
    } catch (_) {
      if (mounted) _actionFailed();
    } finally {
      _reconnecting = false;
    }
  }

  void _systemSession(Map<String, dynamic> result) {
    final terminal = AgentTerminal(
      _backend!,
      result['session'] as String,
      result['command'] as String,
      result['path'] as String,
      tr: tr,
    );
    setState(() {
      _terminals.add(_track(terminal));
      _visibleTerminal = terminal;
    });
  }

  void _aiNode(Map<String, dynamic> node) {
    if (node['kind'] == 'agent') {
      _selectAgent((node['id'] as String).substring(6));
      return;
    }
    final id = node['id'] as String;
    if (!_busy && (id.startsWith('mcp:') || id.startsWith('skills:'))) {
      unawaited(_itemDetails(node));
      return;
    }
    if (node['kind'] != 'cloud') _healthAction(const ['runtime']);
  }

  Map<String, dynamic>? _inspected;
  int _inspection = 0;

  void _dismissInspector() {
    _inspection++;
    if (_inspected != null) setState(() => _inspected = null);
  }

  /// Keep the map mounted while the side panel opens or changes selection.
  Widget _withInspector(Widget map) => LayoutBuilder(
    builder: (context, box) {
      final item = _inspected;
      final wide = box.maxWidth >= 1120;
      final panel = item == null
          ? null
          : Material(
              color: Theme.of(context).colorScheme.surface,
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: tr('Close'),
                      onPressed: _dismissInspector,
                      icon: const Icon(Icons.close),
                    ),
                  ),
                  Expanded(
                    child: ItemDetailsView(
                      key: ObjectKey(item),
                      details: item,
                      tr: tr,
                      onClose: _dismissInspector,
                    ),
                  ),
                ],
              ),
            );
      return Stack(
        children: [
          Positioned.fill(
            child: Row(
              children: [
                Expanded(child: map),
                if (panel != null && wide) SizedBox(width: 380, child: panel),
              ],
            ),
          ),
          if (panel != null && !wide) Positioned.fill(child: panel),
        ],
      );
    },
  );

  bool _currentItemRequest(int request, Object origin) =>
      mounted &&
      request == _inspection &&
      origin == (_screen, _selected) &&
      _mainTab == MainTab.map &&
      !_pageOpen &&
      !_keysBlocked;

  Future<void> _itemDetails(Map<String, dynamic> node) async {
    final id = node['id'] as String;
    final request = ++_inspection;
    final origin = (_screen, _selected);
    Map<String, dynamic> details;
    try {
      details = id.startsWith('mcp:')
          ? await _client.detailsMcp(name: id.substring(4))
          : await _client.detailsSkills(path: id.substring(7));
    } catch (_) {
      if (_currentItemRequest(request, origin)) {
        _dismissInspector();
        _mapNote(tr('Could not load this item. Try again.'));
      }
      return;
    }
    if (!_currentItemRequest(request, origin)) return;
    if (_mapOnScreen) {
      setState(() => _inspected = details);
    } else {
      await _cardReview(
        '${details['title']}',
        (yes, no) => ItemDetailsView(details: details, tr: tr, onClose: no),
      );
    }
  }

  Future<void> _itemActions(String kind, String id) async {
    // _keysBlocked includes _navigationBlocked and therefore _busy.
    // The review itself sets _busy while its own controls remain usable.
    if (_keysBlocked) return;
    _dismissInspector();
    final request = ++_inspection;
    final origin = (_screen, _selected);
    Map<String, dynamic> data;
    try {
      data = await _client.connectionsSnapshot();
    } catch (_) {
      if (_currentItemRequest(request, origin)) {
        _mapNote(tr('Could not load this item. Try again.'));
      }
      return;
    }
    if (!_currentItemRequest(request, origin)) return;
    final item = (data[kind] as List)
        .cast<Map>()
        .where((row) => row['id'] == id)
        .firstOrNull;
    if (item == null) {
      _mapNote(tr('Could not load this item. Try again.'));
      return;
    }
    final agents = (data['agents'] as List).cast<Map>().where(
      (a) => a[kind] == true,
    );
    Map<String, dynamic>? preview;
    await _cardReview(
      '${tr('Manage access')} · $id',
      (yes, no) => TaskReview(
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (agents.isEmpty) Text(tr('No matching agents are installed.')),
            for (final a in agents)
              SwitchListTile(
                title: Text('${a['name']}'),
                value: (item['agents'] as List).contains(a['command']),
                onChanged: (on) {
                  preview = {
                    'kind': kind,
                    'command': a['command'],
                    'item': id,
                    'remove': !on,
                  };
                  no();
                },
              ),
            if (kind == 'mcp')
              McpServerTools(
                name: id,
                busy: false,
                tr: tr,
                call: (method, params) => _backend!.call(method, params),
                run: _quietTask,
              ),
          ],
        ),
        actions: [TextButton(onPressed: no, child: Text(tr('Close')))],
      ),
    );
    if (preview case final change? when mounted) {
      await _connectionPreview(change);
    }
  }

  Future<void> _loadAddonCatalog() async {
    await _quietCatalog;
    final result = await _addonOperation('addons.catalog', const {});
    if (!mounted || result == null) return;
    setState(
      () => _addonEntries = (result['entries'] as List)
          .cast<Map<String, dynamic>>(),
    );
    unawaited(_loadAddonHints());
  }

  Future<void> _reloadAddonCatalog() async {
    await _quietCatalog;
    // Refresh the already-consented catalog without replacing the install result.
    final prior = _card;
    setState(() {
      _busy = true;
      _taskActive = true;
      if (prior != null) {
        _card = TaskCardSpec(
          title: prior.title,
          child: prior.child,
          closable: false,
        );
      }
    });
    try {
      final started = await _client.addonsCatalog();
      while (mounted) {
        final status = await _client.tasksStatus(
          task: started['task'] as String,
        );
        if (status['state'] == 'done') {
          final result = status['result'] as Map<String, dynamic>;
          setState(
            () => _addonEntries = (result['entries'] as List)
                .cast<Map<String, dynamic>>(),
          );
          return;
        }
        if (status['state'] != 'running') {
          throw StateError('Catalog refresh failed');
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _addonEntries = null);
        ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
          SnackBar(content: Text(tr('The action could not be completed.'))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _card = prior;
          _busy = false;
          _taskActive = false;
        });
      }
    }
  }

  /// An add-on .zip chosen on this PC: its own signature decides; it is
  /// reviewed like a catalog entry before the worker installs it.
  Future<void> _installAddonFile() async {
    if (_busy) return;
    final file = await PopupGuard.around(
      () => openFile(
        acceptedTypeGroups: [
          XTypeGroup(label: tr('Add-on (.zip)'), extensions: const ['zip']),
        ],
      ),
    );
    if (file == null || !mounted) return;
    Map<String, dynamic> preview;
    try {
      preview = await _client.addonsFilePreview(path: file.path);
    } catch (_) {
      _actionFailed();
      return;
    }
    if (!mounted) return;
    // An update of a running agent's own add-on waits (the core refuses
    // its install too); the preview names the add-on.
    final id = preview['id'] as String?;
    if (id != null && _lockedAddons.containsKey(id)) return _addonsLocked(id);
    final confirmed = await _cardReview(
      tr('Add-ons'),
      (yes, no) => AddonInstallReview(
        item: preview,
        tr: tr,
        onConfirm: yes,
        onCancel: no,
      ),
    );
    if (!mounted || !confirmed) {
      if (mounted) setState(() => _card = null);
      return;
    }
    final result = await _addonOperation('addons.file_install', {
      'preview': preview['preview'],
    });
    if (!mounted || result == null) return;
    setState(() {
      _selected = null;
      _agentInfo = null;
    });
    ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            '{0} is installed; switch it on on its card.',
          ).replaceAll('{0}', '${preview['name']}'),
        ),
      ),
    );
  }

  Future<bool> _installAddon(
    Map<String, dynamic> entry, {
    bool enableAfter = false,
  }) async {
    if (_busy) return false;
    // An update of a running agent's own add-on waits; Get add-on is new.
    final id = entry['id'] as String?;
    if (id != null && _lockedAddons.containsKey(id)) {
      _addonsLocked(id);
      return false;
    }
    final confirmed = await _cardReview(
      tr('Add-ons'),
      (yes, no) =>
          AddonInstallReview(item: entry, tr: tr, onConfirm: yes, onCancel: no),
    );
    if (!mounted || !confirmed) return false;
    final result = await _addonOperation('addons.install', {
      'preview': entry['preview'],
    });
    if (!mounted) return false;
    if (_backend?.isConnected ?? false) await _reloadAddonCatalog();
    if (!mounted || result == null) return false;
    setState(() {
      _selected = null;
      _agentInfo = null;
    });
    if (enableAfter && id != null && result['enabled'] != true) {
      await _toggleAddon(id, true);
      if (!mounted) return false;
      final item = _addons.where((a) => a['id'] == id).firstOrNull;
      return item?['enabled'] == true && item?['loaded'] == true;
    }
    if (result['enabled'] == true && result['loaded'] != true) {
      _actionFailed();
      return false;
    }
    return true;
  }

  /// A step of the first-agent guide left it (providers, connections, a
  /// sign-in or test terminal): Back returns to the guide, refreshed, so the
  /// step just done shows as done.
  /// The app's short name (app.identity), for names the user sees in
  /// systemctl; loaded when Settings first opens.
  String? _shortName;

  bool _guideReturn = false;
  final _guideTerminals = <AgentTerminal>{};

  /// The local helper's choices for Settings (helper.snapshot).
  Map<String, dynamic>? _helpers;
  int _helpersRevision = 0;

  Future<void> _loadHelpers() async {
    final revision = ++_helpersRevision;
    try {
      final found = await _client.helperSnapshot();
      if (mounted && revision == _helpersRevision) {
        setState(() => _helpers = found);
      }
    } catch (_) {
      // Keep any last-known helper snapshot on a transient failure.
    }
  }

  Future<void> _loadShortName() async {
    try {
      final identity = await _client.appIdentity();
      if (mounted) setState(() => _shortName = '${identity['short_name']}');
    } catch (_) {
      // the description then names no service
    }
  }

  void _backToGuideIfFromIt() {
    if (!_guideReturn) return;
    _guideReturn = false;
    _openGuide(fromQuestion: _returnToQuestion);
  }

  Future<void> _openGuide({bool fromQuestion = false}) async {
    if (!mounted || _busy || _taskActive || _showGuide && _guide.loading) {
      if (fromQuestion && mounted && !_closing && !_departing) {
        setState(() => _askOpen = true);
      }
      return;
    }
    _returnToQuestion = fromQuestion;
    _guideReturn = false;
    setState(() {
      _showGuide = true;
      _focusCategory = null;
      _browser = null;
      _showProviders = false;
      _showConnections = false;
      _showSettings = false;
      _visibleTerminal = null;
    });
    await _guide.refresh(replace: true);
  }

  Future<void> _chooseGuide(String route) async {
    if (_busy || _guide.loading) return;
    setState(() => _busy = true);
    try {
      await _guide.choose(route);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retryGuide() async {
    if (_busy || _guide.loading) return;
    final saving = _guide.choiceFailed;
    if (saving) setState(() => _busy = true);
    try {
      await _guide.retry();
    } finally {
      if (mounted && saving) setState(() => _busy = false);
    }
  }

  /// A step that ended on the guide has nothing to return from.
  Future<void> _guideStep(Future<void> step) async {
    await step;
    if (_showGuide) _guideReturn = false;
  }

  void _leaveGuide() {
    _guide.cancelPending();
    setState(() {
      _showGuide = false;
      _guideReturn = false;
    });
    if (_returnToQuestion) _openAskAi();
  }

  void _finishGuide() {
    _leaveGuide();
    setState(() => _showMap = true);
  }

  void _closeGroupFocus() {
    setState(() => _focusCategory = null);
    _backToGuideIfFromIt();
  }

  Future<void> _openGuideAddons() async {
    if (_busy) return;
    int? category;
    final fromGuide = _showGuide;
    final chosen = await _cardReview(
      tr('Add-ons'),
      (yes, no) => TaskReview(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Choose the add-ons to check.')),
            for (final entry in const [(1, 'Agents'), (2, 'Providers')])
              ListTile(
                title: Text(tr(entry.$2)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  category = entry.$1;
                  yes();
                },
              ),
          ],
        ),
        actions: [TextButton(onPressed: no, child: Text(tr('Cancel')))],
      ),
    );
    if (!mounted || !chosen || category == null) return;
    setState(() => _card = null);
    await _openGroups(category: category!, fromGuide: fromGuide);
  }

  /// A map add card, or the same action on a column's own page: the MCP
  /// catalog, the skills search, or the model download of the local LLM
  /// that serves a folder.
  Future<void> _openAdd(String kind, [String runtime = '']) async {
    if (_busy) return;
    _dismissInspector();
    if (kind == 'discover' || kind == 'mcp' || kind == 'skills') {
      if (kind == 'discover' && !_showConnections) {
        _discoverFromConnections = false;
      }
      setState(() {
        _focusCategory = null;
        _showGuide = false;
        _showSettings = false;
        _showProviders = false;
        _showConnections = true;
        _connectionsOpen = kind;
      });
      await _refresh();
      return;
    }
    try {
      final data = await _client.providersSnapshot();
      if (!mounted) return;
      final local = (data['local'] as List? ?? const [])
          .cast<Map<String, dynamic>>()
          .where((r) => r['installed'] == true)
          .toList();
      final chosen =
          local.where((r) => r['key'] == runtime).firstOrNull ??
          (runtime.isEmpty ? local.firstOrNull : null);
      setState(() {
        _providers = data;
        _focusCategory = null;
        if (chosen == null || chosen['key'] == 'strata') {
          // No local LLM to download for: Providers and models says why.
          _showProviders = true;
        }
      });
      if (chosen != null && chosen['key'] != 'strata') _browseModels(chosen);
    } catch (_) {
      _actionFailed();
    }
  }

  void _guideAction(String command, String action) {
    _connectionCommand = command.isEmpty ? null : command;
    final fromGuide = _showGuide || _guideReturn && _focusCategory != null;
    _guideReturn = fromGuide && action != 'addons' && action != 'existing';
    _guideFrom = null; // the page this step opens returns to the guide
    if (action == 'addons') {
      unawaited(_openGuideAddons());
      return;
    }
    if (action == 'existing') {
      _openExisting();
      return;
    }
    if (['install', 'login', 'verify'].contains(action)) {
      unawaited(_guideStep(_agentAction(command, action)));
      return;
    }
    // The agent the app installs itself has no checksummed release to take
    // here: its recipe (an installer step shows what to do).
    if (action == 'install-agent') {
      unawaited(_guideStep(_agentAction(command, 'install')));
      return;
    }
    if (action == 'install-node') {
      unawaited(_guideStep(_agentAction('node', 'install', kind: 'tool')));
      return;
    }
    if (action == 'install-tool' || action == 'install-runtime') {
      unawaited(
        _guideStep(
          _installProgram(
            action == 'install-tool' ? 'tool' : 'runtime',
            command,
          ),
        ),
      );
      return;
    }
    setState(() {
      _showGuide = false;
      _showProviders = action == 'providers';
      _showConnections = action == 'connections';
      _showSettings = false;
    });
    _refresh();
  }

  /// The guide's starter model, as the Models page downloads one: a GGUF
  /// file into the local LLM's folder, or Ollama's pull of it (a durable
  /// job, continued after an interruption).
  Future<void> _downloadStarter(
    String key,
    Map<String, dynamic> starter,
  ) async {
    if (_busy) return;
    final runtime = await _localRuntime(key);
    final pull = runtime?['download'] == 'pull';
    final result = await _providerOperation(
      pull ? 'models.pull' : 'models.download',
      pull
          ? {'key': key, 'name': 'hf.co/${starter['repo']}'}
          : {
              'key': key,
              'repo': starter['repo'],
              'file': starter['file'],
              'size': starter['size'],
            },
      tr('Download model'),
    );
    if (result != null && mounted) await _openGuide();
  }

  /// A program the app installs itself (mise, a local LLM): the release is
  /// looked up, reviewed (build, service) and installed in the worker.
  Future<bool> _installProgram(
    String kind,
    String key, {
    String? maintenance,
  }) async {
    if (_busy) return false;
    final verb = switch (maintenance) {
      'update' => tr('Update'),
      'repair' => tr('Repair'),
      _ => null,
    };
    var root = '';
    InstallerChoice? previous;
    while (true) {
      final preview = await _addonOperation('installers.preview', {
        'kind': kind,
        'key': key,
        if (maintenance == null)
          'install_root': root
        else
          'maintenance': maintenance,
        if (previous != null) 'build': previous.build,
      }, title: verb);
      if (!mounted || preview == null) return false;
      final title = verb == null
          ? tr('Install {0}').replaceAll('{0}', '${preview['name']}')
          : '$verb · ${preview['name']}';
      // A stale or incompatible core must not turn a repair or update
      // request into a fresh installation with a different destination.
      if (maintenance != null &&
          (preview['manual'] == true ||
              preview['maintenance'] != maintenance ||
              preview['key'] != key ||
              preview['kind'] != kind ||
              preview['command'] != null ||
              (preview['installer'] as String? ?? '').isEmpty ||
              (preview['folder'] as String? ?? '').isEmpty)) {
        await _cardReview(
          title,
          (_, close) => TaskReview(
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(maintenanceNotice(preview['reason']))),
                if (preview['path'] case final String path when path.isNotEmpty)
                  SelectableText(path),
              ],
            ),
            actions: [TextButton(onPressed: close, child: Text(tr('Close')))],
          ),
        );
        return false;
      }
      final choice = InstallerChoice(preview['build'] as String? ?? '')
        ..startNow = previous?.startNow ?? false
        ..startAtLogin = previous?.startAtLogin ?? false;
      String? next;
      if (!await _cardReview(
            title,
            (yes, no) => InstallerReview(
              preview: preview,
              choice: choice,
              root: root,
              onFolder: (folder) {
                next = folder;
                yes();
              },
              tr: tr,
              onConfirm: yes,
              onCancel: no,
            ),
          ) ||
          !mounted) {
        if (mounted) setState(() => _card = null);
        return false;
      }
      if (next != null || choice.build != (preview['build'] ?? '')) {
        root = next ?? root;
        previous = choice;
        continue;
      }
      final result = await _addonOperation('installers.install', {
        'installer': preview['installer'],
        'start_now': choice.startNow,
        'start_at_login': choice.startAtLogin,
      }, title: verb);
      if (!mounted || result == null) return false;
      setState(() {
        _card = null;
        if (maintenance != null) {
          _updates = [
            for (final update in _updates)
              if (update['key'] != key || update['kind'] != kind) update,
          ];
        }
      });
      ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
        SnackBar(
          content: Text(
            verb == null
                ? tr(
                    '{0} is installed.',
                  ).replaceAll('{0}', '${preview['name']}')
                : '$title · ${tr('Completed')}',
          ),
        ),
      );
      if (_showGuide) {
        await _openGuide();
      } else {
        await _refresh();
      }
      return true;
    }
  }

  /// An API key put where the agent reads it: reviewed, typed into a hidden
  /// field, handed to the worker; the field is cleared right away.
  /// What an agent may do without asking (agents.security); a changed
  /// setting is reviewed as a connection preview (backup, Undo).
  Future<void> _security(String command) async {
    if (_busy) return;
    Map<String, dynamic> report;
    try {
      report = await _client.agentsSecurity(command: command);
    } catch (_) {
      _actionFailed();
      return;
    }
    if (!mounted) return;
    (String, dynamic)? change;
    await _cardReview(
      tr('Security settings'),
      (yes, no) => AgentSecurityView(
        report: report,
        tr: tr,
        onChange: (key, value) {
          change = (key, value);
          no();
        },
        onClose: no,
      ),
    );
    final chosen = change;
    if (!mounted || chosen == null) return;
    await _connectionPreview({
      'command': command,
      'key': chosen.$1,
      'value': chosen.$2,
    }, method: 'agents.security_preview');
  }

  Future<void> _apiKey(String command) async {
    if (_busy) return;
    Map<String, dynamic> preview;
    try {
      preview = await _client.agentsKeyPreview(command: command);
    } catch (_) {
      _actionFailed();
      return;
    }
    if (!mounted) return;
    final field = TextEditingController();
    final name = '${preview['name']}';
    final confirmed = await _cardReview(
      tr('API key for {0}').replaceAll('{0}', name),
      (yes, no) => ApiKeyReview(
        preview: preview,
        controller: field,
        tr: tr,
        onConfirm: yes,
        onCancel: no,
      ),
    );
    final key = field.text.trim();
    field.clear();
    // Freed once the card that used it is gone.
    WidgetsBinding.instance.addPostFrameCallback((_) => field.dispose());
    if (!mounted || !confirmed) {
      if (mounted) setState(() => _card = null);
      return;
    }
    Map<String, dynamic>? result;
    try {
      final started = await _client.agentsKeyApply(
        preview: preview['preview'],
        key: key,
      );
      if (!mounted) return;
      result = await _runTask(
        operation: 'agents.key',
        existingTask: started['task'] as String,
        title: tr('API key for {0}').replaceAll('{0}', name),
      );
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    setState(() => _card = null);
    final ok = result?['ok'] == true;
    final message = '${result?['message'] ?? ''}';
    ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? tr('{0}: the API key is set up.').replaceAll('{0}', name)
              : tr('{0} did not take the key: {1}')
                    .replaceAll('{0}', name)
                    .replaceAll('{1}', message.isEmpty ? '?' : message),
        ),
      ),
    );
    await _refresh();
  }

  Future<void> _openAgentActivity(String command, {String? instance}) async {
    final context = _navigator.currentContext;
    if (context == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AgentActivityDialog(
        fetch: (selected) => _client.agentsActivityReport(
          command: command,
          instance: selected ?? instance,
        ),
        tr: tr,
      ),
    );
  }

  Future<bool> _agentAction(
    String command,
    String action, {
    String? kind,
    String? effort,
  }) async {
    if (effort != null &&
        (action != 'verify' ||
            !_offersEffort(command) ||
            !effortLabels.containsKey(effort))) {
      return false;
    }
    if (action == 'activity') {
      await _openAgentActivity(command);
      return true;
    }
    if (action == 'key') {
      await _apiKey(command);
      return true;
    }
    if (action == 'security') {
      await _security(command);
      return true;
    }
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      var plan = await _client.agentsActionPreview(
        command: command,
        action: action,
        kind: kind,
        effort: effort,
        installRoot: action == 'install' && kind == null ? '' : null,
      );
      if (!mounted) return false;
      if (effort != null &&
          (plan['effort'] != effort ||
              plan['command'] != command ||
              plan['action'] != action ||
              plan['runnable'] != true ||
              (plan['commands'] as List? ?? const []).isEmpty ||
              (plan['preview'] as String? ?? '').isEmpty ||
              plan['install_folder'] != null ||
              !_offersEffort(command))) {
        _mapNote(tr('Not available in this version'));
        return false;
      }
      if (Platform.isLinux &&
          (action == 'repair' || action == 'update') &&
          (plan['command'] != command || plan['action'] != action)) {
        throw StateError('Unexpected maintenance preview');
      }
      if (action == 'login' && (plan['logins'] as List).length > 1) {
        int? index;
        final chosen = await _cardReview(
          tr('Sign in…'),
          (yes, no) => TaskReview(
            content: Column(
              children: [
                for (var i = 0; i < (plan['logins'] as List).length; i++)
                  ListTile(
                    title: Text(plan['logins'][i] as String),
                    onTap: () {
                      index = i;
                      yes();
                    },
                  ),
              ],
            ),
            actions: [TextButton(onPressed: no, child: Text(tr('Cancel')))],
          ),
        );
        if (!chosen || index == null) return false;
        plan = await _client.agentsActionPreview(
          command: command,
          action: action,
          login: index,
        );
      }
      var root = '';
      var folderUnavailable = false;
      while (mounted) {
        String? next;
        if (!await _cardReview(
          tr(actionLabel(action)),
          (yes, no) => AgentActionReview(
            plan: plan,
            root: root,
            folderUnavailable: folderUnavailable,
            onFolder: (folder) {
              next = folder;
              yes();
            },
            tr: tr,
            onConfirm: yes,
            onCancel: no,
          ),
        )) {
          return false;
        }
        if (next == null || !mounted) break;
        try {
          plan = await _client.agentsActionPreview(
            command: command,
            action: action,
            kind: kind,
            installRoot: next,
          );
          root = next!;
          folderUnavailable = false;
        } catch (_) {
          if (!mounted) return false;
          // Keep the last reviewed path and commands together for another pick.
          folderUnavailable = true;
        }
      }
      if (!mounted) return false;
      final result = await _client.agentsActionApply(preview: plan['preview']);
      _mapStale = true;
      if (!mounted) return false;
      _taskResult(tr(actionLabel(action)), result);
      if (result['session'] != null) {
        final terminal = AgentTerminal(
          _backend!,
          result['session'] as String,
          result['command'] as String,
          result['path'] as String,
          tr: tr,
        );
        if (_guideReturn) _guideTerminals.add(terminal);
        setState(() {
          _card = null;
          _terminals.add(_track(terminal));
          _visibleTerminal = terminal;
          _showGuide = false;
        });
      }
      await _refresh();
      return true;
    } catch (_) {
      _actionFailed();
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, dynamic>?> _providerOperation(
    String operation,
    Map<String, dynamic> params,
    String title,
  ) async {
    setState(() {
      _taskActive = true;
      _busy = true;
    });
    try {
      final result = await _runTask(
        operation: operation,
        params: params,
        title: title,
      );
      // A new llama.cpp model is measured for this card (task 029).
      if (result != null &&
          operation == 'models.download' &&
          params['key'] == 'llamacpp') {
        _tuneAfterBusy = true;
      }
      return result;
    } finally {
      if (mounted) {
        setState(() {
          _taskActive = false;
          _busy = false;
        });
      }
      if (_tuneAfterBusy && mounted) {
        _tuneAfterBusy = false;
        unawaited(_tuneUntuned());
      }
    }
  }

  bool _tuneAfterBusy = false, _tuning = false;
  Timer? _tuneTimer;

  bool get _autoTuneEnabled =>
      mounted &&
      _supportsModelTuning &&
      (_snapshot?['settings'] as Map?)?['llama_auto_tune'] == true;

  void _scheduleAutoTune() {
    _tuneTimer?.cancel();
    if (_autoTuneEnabled) {
      _tuneTimer = Timer(tuneDelay, () => unawaited(_tuneUntuned()));
    }
  }

  /// The measurement's lines for the review and the message.
  List<String> _tuneLines(Map<String, dynamic> plan) => [
    for (final m in (plan['models'] as List? ?? const []).cast<Map>())
      tr('{0}: context {1} · {2} tokens/s prompt · {3} tokens/s answer')
          .replaceAll('{0}', '${m['name']}')
          .replaceAll('{1}', shortNumber(m['ctx']))
          .replaceAll('{2}', '${m['pp']}')
          .replaceAll('{3}', '${m['tg']}'),
    for (final s in (plan['skipped'] as List? ?? const []).cast<Map>())
      if (s['ctx'] is int && s['ubatch'] is int)
        "${s['name']} · ${tr('Measured context')} ${s['ctx']} · "
            "${tr('Physical batch size')} ${s['ubatch']}\n${tr(s['reason'] as String)}"
      else
        tr(
          'Not measured: {0}',
        ).replaceAll('{0}', '${s['name']} (${tr(s['reason'] as String)})'),
  ];

  /// Measure and tune, asked for in the Performance view: the measurement
  /// runs with its progress shown, then the preview to apply (backup, Undo).
  Future<bool> _measureAndTune(
    String key,
    List<String>? models,
    String goal, {
    Future<List<String>?> Function()? reviewSetup,
  }) async {
    if (_busy) return false;
    final title = tr('Measure and tune');
    Map<String, dynamic>? plan;
    setState(() => _busy = true);
    try {
      final started = await _client.modelsTune(
        key: key,
        models: models,
        goal: goal,
      );
      if (!mounted) return false;
      plan = await _runTask(
        operation: 'models.tune',
        // The caller owns the result. A generic success card would hide a
        // refusal and keep _reviewAside waiting for the user to close it.
        quiet: true,
        existingTask: started['task'] as String,
        title: title,
      );
    } catch (_) {
      if (mounted) _actionFailed();
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || plan == null) return false;
    if (plan['refused'] is String) {
      // Configuration returns to its draft when the user closes the reason.
      final reason = tr(plan['refused'] as String);
      await _cardReview(
        title,
        (yes, no) => TaskReview(
          content: KeyedSubtree(
            key: const ValueKey('tune-refused'),
            child: Text(reason),
          ),
          actions: [TextButton(onPressed: no, child: Text(tr('Close')))],
        ),
      );
      return false;
    }
    if ((plan['models'] as List? ?? const []).isEmpty &&
        (plan['skipped'] as List? ?? const []).isNotEmpty) {
      await _cardReview(
        title,
        (yes, no) => TaskReview(
          content: Text(_tuneLines(plan!).join('\n')),
          actions: [TextButton(onPressed: no, child: Text(tr('Close')))],
        ),
      );
      return false;
    }
    if (plan['plan'] is! String) return false;
    final notes = reviewSetup == null ? const <String>[] : await reviewSetup();
    if (!mounted || notes == null) return false;
    return _connectionPreview(
      const {},
      ready: {
        ...plan,
        'notes': [
          ...notes,
          ..._tuneLines(plan),
          ...(plan['notes'] as List? ?? const []),
        ],
      },
    );
  }

  /// When enabled, test new models and retest after a llama.cpp build
  /// change. A busy GPU or missing installation defers the work. The
  /// message after applying settings offers Undo.
  Future<void> _tuneUntuned() async {
    if (!_autoTuneEnabled || _tuning) return;
    _tuning = true;
    try {
      // Refused while the core runs four tasks: tried again a few times.
      Map<String, dynamic>? facts;
      for (var tries = 0; facts == null; tries++) {
        if (!_autoTuneEnabled) return;
        try {
          facts = await _readTuning('llamacpp');
        } on BackendError {
          lastRefusal = null;
          if (tries + 1 >= tuneTries || !mounted) rethrow;
          await Future<void>.delayed(tuneDelay);
        }
      }
      final untuned = (facts['untuned'] as List? ?? const []).cast<String>();
      if (untuned.isEmpty || !_autoTuneEnabled || _busy) return;
      final started = await _client.modelsTune(
        key: 'llamacpp',
        models: untuned,
      );
      final plan = await _awaitTask(
        'models.tune',
        started,
        stopped: () {
          if (_autoTuneEnabled) return false;
          if (mounted) unawaited(_cancelTask(started['task'] as String));
          return true;
        },
      );
      // An open card (a review's result with its Undo) is never applied
      // behind: its Undo would change, and Ask AI waits for it (Codex).
      if (!_autoTuneEnabled ||
          _busy ||
          _card != null ||
          plan['refused'] is String ||
          plan['plan'] is! String ||
          (plan['models'] as List? ?? const []).isEmpty) {
        return;
      }
      _mapStale = true;
      var result = await _client.connectionsApply(plan: plan['plan'] as String);
      if (result['task'] is String) {
        result = await _awaitTask('connections.apply', result);
      }
      if (!mounted) return;
      // The views show the new contexts and the Undo (as after any apply).
      final undo = result['undo'] as String?;
      setState(() => _connectionUndo = undo);
      if (!_busy) await _refresh();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(_navigator.currentContext!);
      messenger.showSnackBar(
        SnackBar(
          key: const ValueKey('tuned-message'),
          duration: const Duration(seconds: 12),
          content: Text(
            tr(
              'Measured for this card: {0}',
            ).replaceAll('{0}', _tuneLines(plan).join('; ')),
          ),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: tr('Undo'),
                  onPressed: () {
                    if (!_keysBlocked) {
                      unawaited(_undoConnection(token: undo));
                    }
                  },
                ),
        ),
      );
    } catch (_) {
      lastRefusal = null; // In the background: nobody asked for it.
    } finally {
      _tuning = false;
    }
  }

  Widget _mapControls(Map<String, dynamic> node) {
    final command = (node['id'] as String).replaceFirst('agent:', '');
    final terminals = _terminals
        .where((t) => t.command == command && !t.ended)
        .toList();
    final activity = (_graph?['activity'] as Map?)?[command] as Map?;
    final agentRunning =
        terminals.isNotEmpty ||
        node['status'] == 'running' ||
        activity?['working'] == true ||
        ((activity?['instances'] as num?)?.toInt() ?? 0) > 0;
    const compact = BoxConstraints(minWidth: 26, minHeight: 24);
    return SizedBox(
      height: 26,
      child: Row(
        children: [
          if (node['kind'] != 'cloud')
            IconButton(
              key: ValueKey('details-${node['id']}'),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: compact,
              tooltip: tr('Details'),
              onPressed: () => _aiNode(node),
              icon: const Icon(Icons.info_outline, size: 16),
            ),
          if (node['kind'] == 'runtime' && _tunable(node))
            IconButton(
              key: ValueKey('performance-${node['id']}'),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: compact,
              // The performance settings (Uwe: named Setup on the map).
              tooltip: tr('Setup'),
              onPressed: () => _mapPerformance(node),
              icon: const Icon(Icons.speed, size: 16),
            ),
          if (node['kind'] == 'runtime')
            IconButton(
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: compact,
              tooltip: tr(node['status'] == 'running' ? 'Stop' : 'Start'),
              onPressed: () => _mapRuntimeControl(node),
              icon: Icon(
                node['status'] == 'running' ? Icons.stop : Icons.play_arrow,
                size: 16,
              ),
            ),
          if (_desktopClient(command) case final String client
              when node['kind'] == 'agent')
            IconButton(
              key: ValueKey('start-agent-$command'),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: compact,
              tooltip: tr('Open app'),
              onPressed: () => _launchClient(client, 'desktop'),
              icon: const Icon(Icons.desktop_windows_outlined, size: 16),
            )
          else if (node['kind'] == 'agent') ...[
            IconButton(
              key: ValueKey('usage-agent-$command'),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: compact,
              tooltip: tr('Usage'),
              onPressed: () =>
                  _openAgentUsage(command, tr(node['label'] as String)),
              icon: const Icon(Icons.bar_chart_outlined, size: 16),
            ),
            IconButton(
              key: ValueKey('start-agent-$command'),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: compact,
              tooltip: tr('Start'),
              onPressed: () {
                final projects =
                    (_snapshot?['projects'] as Map?)?[command] as Map?;
                if (projects != null) {
                  _start({
                    'command': command,
                    'path': projects['default'],
                    'outside': false,
                  });
                }
              },
              icon: const Icon(Icons.play_arrow, size: 16),
            ),
            if (terminals.isNotEmpty)
              IconButton(
                key: ValueKey('console-agent-$command'),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                constraints: compact,
                tooltip: tr('Console'),
                onPressed: () =>
                    setState(() => _visibleTerminal = terminals.first),
                icon: const Icon(Icons.terminal, size: 15),
              ),
            if (agentRunning)
              IconButton(
                key: ValueKey('stop-agent-$command'),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                constraints: compact,
                tooltip: tr('Stop'),
                onPressed: () => terminals.isNotEmpty
                    ? _stopTerminal(terminals.first)
                    : _haltMapAgent(command),
                icon: Builder(
                  builder: (context) => Icon(
                    Icons.stop,
                    size: 16,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _mapRuntimeControl(Map<String, dynamic> node) async {
    if (_busy) return;
    final action = node['status'] == 'running' ? 'Stop' : 'Start';
    final yes = await _cardReview(
      tr(action),
      (confirm, cancel) => TaskReview(
        content: Text('${tr(action)} ${node['label']}?'),
        actions: [
          TextButton(onPressed: cancel, child: Text(tr('Cancel'))),
          FilledButton(onPressed: confirm, child: Text(tr(action))),
        ],
      ),
    );
    if (!yes) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    await _providerOperation(
      action == 'Stop' ? 'runtime.stop' : 'runtime.start',
      {'key': (node['id'] as String).substring(8)},
      tr(action),
    );
  }

  Future<void> _haltMapAgent(String command) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final reply = await _client.agentsHaltPreview(command: command);
      if (!mounted) return;
      final instances = [
        for (final raw in reply['instances'] as List)
          if (raw is Map) Map<String, dynamic>.from(raw),
      ];
      String? token = instances.length == 1
          ? instances.single['preview'] as String?
          : null;
      final yes = await _cardReview(
        tr('Stop external instance'),
        (confirm, cancel) => StatefulBuilder(
          builder: (context, setModalState) => TaskReview(
            content: Column(
              children: [
                for (final item in instances)
                  ListTile(
                    selected: token == item['preview'],
                    leading: Icon(
                      token == item['preview']
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(item['label'] as String),
                    onTap: () =>
                        setModalState(() => token = item['preview'] as String),
                  ),
              ],
            ),
            actions: [
              TextButton(onPressed: cancel, child: Text(tr('Cancel'))),
              FilledButton(
                key: const ValueKey('confirm-halt-agent'),
                onPressed: token == null ? null : confirm,
                child: Text(tr('Stop')),
              ),
            ],
          ),
        ),
      );
      if (!yes || token == null) return;
      final result = await _client.agentsHaltApply(preview: token);
      await _runTask(
        operation: 'agents.halt',
        params: const {},
        existingTask: result['task'] as String,
        title: tr('Stop'),
      );
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mapEdit(Map<String, dynamic> edit) async {
    final nodes = {
      for (final n in (_mapGraph['nodes'] as List).cast<Map<String, dynamic>>())
        n['id'] as String: n,
    };
    if (edit['fixed'] case final Map fixed) {
      // A line that is true but not this app's to take away says why. It
      // waits its turn: an Undo on the screen must not go.
      ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
        SnackBar(
          content: Text(
            '${nodes[fixed['source']]?['label']}: ${fixed['fixed']}',
          ),
        ),
      );
      return;
    }
    if (_busy) return;
    if (edit['forget'] case final String id) {
      await _connectionPreview({
        'name': id.substring('mcp:'.length),
      }, method: 'connections.forget_preview');
      return;
    }
    Map<String, dynamic>? edge = edit['edge'] as Map<String, dynamic>?;
    if (edit['failure'] != null) {
      edge = edit['failure'] as Map<String, dynamic>;
      var repair = false;
      final chosen = await _cardReview(
        tr('Connection'),
        (yes, no) => TaskReview(
          content: Column(
            children: [
              for (final hint in edge!['hints'] as List)
                Text(tr(hint['text'] as String)),
            ],
          ),
          actions: [
            TextButton(onPressed: no, child: Text(tr('Cancel'))),
            if ('${edge['fixed'] ?? ''}'.isEmpty)
              TextButton(onPressed: yes, child: Text(tr('Disconnect'))),
            FilledButton(
              onPressed: () {
                repair = true;
                yes();
              },
              child: Text(tr('Repair')),
            ),
          ],
        ),
      );
      if (mounted) setState(() => _busy = false);
      if (!chosen) return;
      if (repair) {
        await _connectionPreview(
          {'agent': edge['source'], 'target': edge['target']},
          method: 'connections.repair_preview',
          mapDraw: true,
          mapLine:
              '${nodes[edge['source']]?['label']} → ${nodes[edge['target']]?['label']}',
        );
        return;
      }
      // Disconnect was the answer: no second question.
      setState(() => _card = null);
      return _mapEdit({
        'source': edge['source'],
        'target': null,
        'edge': edge,
        'confirmed': true,
      });
    }
    final source = nodes[edit['source']], target = nodes[edit['target']];
    if (source == null) return;
    if (edge != null) {
      final confirmed = edit['confirmed'] == true;
      final old = nodes[edge['target']];
      if (source['kind'] == 'agent' && old?['kind'] == 'cloud') {
        // Only its own provider is a sign-in; another one is set in the
        // agent's own settings and stays as it is.
        if (source['own_provider'] != old!['id']) {
          _mapNote(
            tr('{0} uses {1} through its own settings. Change it there.')
                .replaceAll('{0}', '${source['label']}')
                .replaceAll('{1}', '${old['label']}'),
          );
          return;
        }
        await _agentAction((source['id'] as String).substring(6), 'logout');
        return;
      }
      if (['runtime', 'cloud'].contains(source['kind']) &&
          old?['kind'] == 'model') {
        final chosen = _providerModels[source['id']] == old!['id'];
        final users = (_mapGraph['edges'] as List).cast<Map>().any(
          (e) => e['kind'] == 'default' && e['target'] == old['id'],
        );
        if (chosen && !users) {
          // Only the provider's choice: one short step.
          if (target != null && !_chatModel('${target['label']}')) {
            _mapNote(tr('This model cannot be connected here.'));
            return;
          }
          await _setProviderModel(
            source['id'] as String,
            target?['id'] as String?,
            confirmed: confirmed,
          );
          return;
        }
        // The provider's choice follows its agents: the core moves it in the
        // same Apply and Undo (models.switch_preview).
        await _connectionPreview(
          {'provider': source['id'], 'old': old['id'], 'new': target?['id']},
          method: 'models.switch_preview',
          plainDisconnect: target == null
              ? '${source['label']} → ${old['label']}'
              : null,
          confirmed: confirmed,
          mapDraw: true,
          mapLine: '${source['label']} → ${target?['label'] ?? old['label']}',
        );
        return;
      }
      if (source['kind'] == 'agent' && old?['kind'] == 'model') {
        if (target != null) {
          return _mapEdit({'source': source['id'], 'target': target['id']});
        }
        final provider = (_mapGraph['edges'] as List)
            .cast<Map<String, dynamic>>()
            .where((e) => e['kind'] == 'serves' && e['target'] == old!['id'])
            .firstOrNull;
        if (provider == null) return;
        return _mapEdit({
          'source': source['id'],
          'target': null,
          'edge': {'source': source['id'], 'target': provider['source']},
          'confirmed': confirmed,
        });
      }
      await _connectionPreview(
        {'agent': source['id'], 'old': edge['target'], 'new': target?['id']},
        method: 'connections.move_preview',
        plainDisconnect: target == null
            ? '${source['label']} → ${old?['label'] ?? edge['target']}'
            : null,
        confirmed: confirmed,
        mapDraw: true,
        mapLine: '${source['label']} → ${target?['label'] ?? old?['label']}',
      );
      return;
    }
    if (target == null) return;
    final agent = source['kind'] == 'agent'
        ? source
        : target['kind'] == 'agent'
        ? target
        : null;
    final item = source['kind'] == 'model'
        ? source
        : target['kind'] == 'model'
        ? target
        : agent == source
        ? target
        : source;
    if (item['kind'] == 'model') {
      final provider = (_mapGraph['edges'] as List)
          .cast<Map<String, dynamic>>()
          .where((e) => e['kind'] == 'serves' && e['target'] == item['id'])
          .firstOrNull;
      if (provider == null) return;
      final selected = <String>{
        if (agent != null) (agent['id'] as String).substring(6),
      };
      if (agent == null) {
        final source = nodes[provider['source']];
        if (source?['kind'] == 'runtime') {
          // A provider uses a model: one short step. Agents connected to the
          // provider later get it; nothing else changes now.
          if (!_chatModel('${item['label']}')) {
            _mapNote(tr('This model cannot be connected here.'));
            return;
          }
          await _setProviderModel(
            provider['source'] as String,
            item['id'] as String,
          );
          return;
        }
        // Online: the agents that already use this provider get the model.
        selected.addAll({
          for (final e in (_mapGraph['edges'] as List).cast<Map>())
            if (e['target'] == provider['source'] &&
                const {'uses', 'available'}.contains(e['kind']) &&
                '${e['source']}'.startsWith('agent:'))
              '${e['source']}'.substring(6),
        });
        if (selected.isEmpty) {
          _mapNote(
            tr('Connect {0} to {1} first, then choose this model.')
                .replaceAll('{0}', tr('Agent'))
                .replaceAll('{1}', '${source?['label']}'),
          );
          return;
        }
      }
      await _connectionPreview(
        {
          'provider': provider['source'],
          'model': item['id'],
          'agents': selected.toList(),
        },
        method: 'models.attach_preview',
        mapDraw: true,
        mapLine:
            '${agent?['label'] ?? nodes[provider['source']]?['label'] ?? provider['source']} → ${item['label']}',
      );
      return;
    }
    if (agent == null) return;
    final command = (agent['id'] as String).substring(6);
    if (item['kind'] == 'cloud') {
      // Only its own provider: that sign-in is the agent's (another
      // provider's is not, and the map refuses that line).
      if (agent['own_provider'] != item['id']) {
        _mapNote(
          tr('{0} cannot use {1}.')
              .replaceAll('{0}', '${agent['label']}')
              .replaceAll('{1}', '${item['label']}'),
        );
        return;
      }
      // Its own provider, but a sign-in the app cannot start (as Ask AI).
      if (agent['own_login'] != true) {
        _mapNote(tr('This agent has no sign-in that the app can start.'));
        return;
      }
      await _agentAction(command, 'login');
      return;
    }
    final kind = item['kind'] == 'runtime' ? 'provider' : item['kind'];
    if (!['provider', 'mcp', 'skills'].contains(kind)) return;
    // Only a model this provider really serves (a stale or foreign entry is
    // ignored).
    final chosenId = _providerModels[item['id']];
    final serves =
        kind == 'provider' &&
        nodes[chosenId]?['kind'] == 'model' &&
        (_mapGraph['edges'] as List).cast<Map>().any(
          (e) =>
              e['kind'] == 'serves' &&
              e['source'] == item['id'] &&
              e['target'] == chosenId,
        );
    final chosenLabel = serves ? '${nodes[chosenId]?['label'] ?? ''}' : '';
    final chosenModel = _chatModel(chosenLabel) ? chosenLabel : '';
    await _connectionPreview(
      {
        'kind': kind,
        'command': command,
        'item': (item['id'] as String).substring(
          (item['kind'] as String).length + 1,
        ),
        'remove': false,
        // The provider's chosen model, when it has one an agent can use.
        if (kind == 'provider') 'model': chosenModel,
        if (kind == 'provider') 'use_now': chosenModel.isNotEmpty,
      },
      mapDraw: true,
      mapLine: chosenModel.isEmpty
          ? '${agent['label']} → ${item['label']}'
          : '${agent['label']} → ${item['label']} → $chosenModel',
    );
  }

  Future<bool> _connectionPreview(
    Map<String, dynamic> params, {
    bool author = false,
    String? method,
    String? plainDisconnect,
    bool confirmed = false,
    bool mapDraw = false,
    String? mapLine,
    Map<String, dynamic>? ready,
    Map<String, dynamic>? configuration,
    Future<bool> Function()? beforeApply,
    void Function(String? undo)? onApplied,
  }) async {
    setState(() => _busy = true);
    var applied = false, restartNow = false;
    String? warning, undoToken;
    try {
      final Map<String, dynamic> plan;
      if (ready != null) {
        plan = ready;
      } else {
        plan = method != null
            ? await _backend!.call(method, params)
            : author
            ? await _client.connectionsAuthorPreview(
                agents: params['agents'],
                entry: params['entry'],
                folder: params['folder'] as String?,
                kind: params['kind'] as String,
                name: params['name'] as String?,
              )
            : await _client.connectionsPreview(
                command: params['command'] as String,
                item: params['item'] as String,
                kind: params['kind'] as String,
                model: params['model'] as String?,
                remove: params['remove'] as bool,
                useNow: params['use_now'] as bool?,
              );
      }
      if (!mounted) return false;
      // A line taken away with nothing to warn about needs only a yes.
      final quiet =
          plainDisconnect != null &&
          plan['empty'] != true &&
          (plan['notes'] as List? ?? const []).isEmpty &&
          (plan['contexts'] as List? ?? const []).isEmpty &&
          (plan['model_actions'] as List? ?? const []).isEmpty;
      final compact =
          mapDraw &&
          plan['empty'] != true &&
          (plan['notes'] as List? ?? const []).isEmpty &&
          (plan['contexts'] as List? ?? const []).isEmpty &&
          (plan['model_actions'] as List? ?? const []).isEmpty;
      if (mapDraw && plan['empty'] == true) {
        _mapNote(tr('No changes to apply'));
        return false;
      }
      final verb = method == 'connections.repair_preview'
          ? 'Repair'
          : params['remove'] == true ||
                params['new'] == null && params['old'] != null
          ? 'Disconnect'
          : 'Connect';
      final apply = compact
          ? confirmed ||
                (plainDisconnect != null
                    ? await _askDisconnect(plainDisconnect, plan)
                    : await _askMapChange(tr(verb), mapLine ?? ''))
          : quiet
          ? confirmed || await _askDisconnect(plainDisconnect, plan)
          : await _cardReview(
              tr('Preview'),
              (yes, no) => ConnectionReview(
                plan: plan,
                tr: tr,
                onConfirm: yes,
                onCancel: no,
                restartLabel:
                    configuration?['running'] == true &&
                        configuration?['restart'] == 'service' &&
                        configuration?['can_control'] == true
                    ? 'Restart now'
                    : configuration?['running'] == true &&
                          configuration?['restart'] == 'model_reload' &&
                          configuration?['can_reload'] == true
                    ? 'Reload the model'
                    : null,
                onRestartChanged: (v) => restartNow = v,
              ),
            );
      if (apply) {
        if (beforeApply != null && !await beforeApply()) {
          // Confirming left a progress card for the write that we just refused.
          if (mounted) setState(() => _card = null);
          return false;
        }
        if (!mounted) return false;
        setState(() => _taskActive = true);
        var result = await _client.connectionsApply(
          plan: plan['plan'] as String,
        );
        final queued = result['task'] != null;
        if (compact && queued) {
          result = await _awaitMapTask(result);
          _mapStale = true;
          _connectionUndo = result['undo'] as String?;
          await _refresh(refreshMap: true);
        } else if (queued && mounted) {
          final finished = await _runTask(
            operation: 'connections.apply',
            params: const {},
            existingTask: result['task'] as String,
            title: tr('Apply'),
            quiet: quiet,
          );
          if (finished == null) return false;
          result = finished;
        }
        if (!queued) {
          _connectionUndo = result['undo'] as String?;
          await _refresh(refreshMap: true);
          if (!quiet && !compact) _taskResult(tr('Apply'), result);
        }
        warning = _choiceWarning(result);
        undoToken = result['undo'] as String?;
        if (compact && mounted) {
          // Routine: a short note with Undo, or what went wrong.
          applied = result['ok'] != false;
          if (applied) {
            _appliedMessage(result['undo'] as String?, _choiceWarning(result));
          } else {
            _mapNote(failureText(tr));
          }
        } else if (quiet && mounted) {
          _appliedMessage(result['undo'] as String?, _choiceWarning(result));
          applied = true;
        } else {
          applied = true;
        }
        if (restartNow &&
            applied &&
            result['reload_failed'] != true &&
            configuration != null &&
            mounted) {
          await _runTask(
            operation: configuration['restart'] == 'service'
                ? 'providers.restart'
                : 'providers.reload_model',
            params: {
              'key': configuration['key'],
              if (configuration['restart'] == 'model_reload')
                'model': configuration['model'],
            },
            title: tr(
              configuration['restart'] == 'service'
                  ? 'Restart now'
                  : 'Reload the model',
            ),
          );
        }
        if ((result['context_failures'] as num? ?? 0) > 0 && mounted) {
          ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Configuration saved; some model operations could not be completed.',
                ),
              ),
            ),
          );
        }
      }
    } catch (error) {
      _actionFailed(error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _taskActive = false;
        });
      }
    }
    // connect_page.sync_model_slots: after a provider, model or line change,
    // each local LLM keeps as many models loaded as its agents use.
    if (applied &&
        mounted &&
        (const {
              'models.switch_preview',
              'models.attach_preview',
              'connections.move_preview',
              'connections.repair_preview',
            }.contains(method) ||
            method == null && !author && params['kind'] == 'provider')) {
      await _syncSlots();
      // The slots' window took the message away; what did not follow is
      // said again, with this apply's Undo.
      if (warning != null && mounted) _appliedMessage(undoToken, warning, true);
    }
    if (applied) onApplied?.call(undoToken);
    return applied;
  }

  /// Settings › provider_models: the model each provider uses (map ids).
  Map<String, String> get _providerModels => {
    for (final e
        in ((_snapshot?['settings'] as Map?)?['provider_models'] as Map? ??
                const {})
            .entries)
      '${e.key}': '${e.value}',
  };

  /// connect.chat_models: what an agent can talk to.
  static bool _chatModel(String name) => !RegExp(
    r'tts|tokenizer|embed|whisper|rerank',
    caseSensitive: false,
  ).hasMatch(name);

  /// One step: a provider uses [model] (null: none), with a note and Undo.
  /// The core previews it with the same rules as a model switch on the map
  /// (models.choose_preview); [confirmed] when the user said yes already.
  Future<void> _setProviderModel(
    String provider,
    String? model, {
    bool confirmed = false,
  }) async {
    if (_busy) return;
    Map<String, dynamic> preview;
    try {
      preview = await _client.modelsChoosePreview(
        provider: provider,
        model: model,
      );
    } catch (error) {
      _actionFailed(error);
      return;
    }
    if (!mounted) return;
    if (preview['empty'] == true) {
      _mapNote(tr('No changes to apply'));
      return;
    }
    if (!confirmed &&
        !await _askMapChange(
          tr(model == null ? 'Disconnect' : 'Connect'),
          '${preview['line']}',
        )) {
      return;
    }
    Map<String, dynamic> applied;
    try {
      applied = await _client.modelsChooseApply(
        preview: preview['preview'] as String,
      );
    } catch (error) {
      _actionFailed(error);
      return;
    }
    _mapStale = true;
    if (!mounted) return;
    setState(() {
      final settings = _snapshot?['settings'] as Map?;
      if (settings != null) {
        settings['provider_models'] = {
          for (final e in _providerModels.entries)
            if (e.key != provider) e.key: e.value,
          provider: ?model,
        };
      }
    });
    unawaited(_refresh());
    final undo = applied['undo'] as String;
    final messenger = ScaffoldMessenger.of(_navigator.currentContext!);
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(tr('Succeeded')),
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () {
              if (_keysBlocked) return;
              unawaited(() async {
                try {
                  _mapStale = true;
                  await _client.modelsChooseUndo(undo: undo);
                } catch (error) {
                  _actionFailed(error);
                }
                if (mounted) await _refresh();
              }());
            },
          ),
        ),
      );
  }

  Future<void> _syncSlots() async {
    Map<String, dynamic> plan;
    try {
      plan = await _client.modelsSlotsPreview();
    } catch (_) {
      lastRefusal = null; // A step of its own: nobody asked for it.
      return;
    }
    if (!mounted) return;
    final warnings = (plan['warnings'] as List? ?? const []).cast<String>();
    if (plan['empty'] == true || plan['plan'] is! String) {
      for (final text in warnings) {
        ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
          SnackBar(content: Text(text), duration: const Duration(seconds: 12)),
        );
      }
      return;
    }
    final shown = {
      ...plan,
      'notes': [...(plan['notes'] as List? ?? const []), ...warnings],
    };
    final apply = await _cardReview(
      tr('Preview'),
      (yes, no) =>
          ConnectionReview(plan: shown, tr: tr, onConfirm: yes, onCancel: no),
    );
    if (!apply || !mounted) return;
    setState(() => _busy = true);
    _mapStale = true;
    try {
      var result = await _client.connectionsApply(plan: plan['plan'] as String);
      if (result['task'] != null && mounted) {
        result =
            await _runTask(
              operation: 'connections.apply',
              params: const {},
              existingTask: result['task'] as String,
              title: tr('Apply'),
            ) ??
            const {};
      } else {
        _connectionUndo = result['undo'] as String?;
      }
      if (plan['reload'] == true) await _client.modelsSlotsReload();
      await _refresh();
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Undo of a model folder move made from Ask AI.
  Future<void> _undoMove() async {
    final token = _moveUndo;
    if (token == null || _busy) return;
    final result = await _addonOperation('system.move_undo', {'undo': token});
    if (result?['ok'] == true && mounted) setState(() => _moveUndo = null);
    await _reloadSystem();
    await _refreshSystem(false, quiet: true);
  }

  Future<bool> _askDisconnect(String line, Map<String, dynamic> plan) async {
    final yes = await _review(
      () => showDialog<bool>(
        context: _navigator.currentContext!,
        builder: (context) => AlertDialog(
          key: const ValueKey('disconnect-dialog'),
          title: Text(tr('Disconnect')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line),
              for (final action in plan['model_actions'] as List? ?? const [])
                Text(
                  '${tr(action['operation'] == 'model.load' ? 'Load' : 'Unload')}: ${action['model']}',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Apply')),
            ),
          ],
        ),
      ),
    );
    return yes == true;
  }

  Future<bool> _askMapChange(String title, String line) async =>
      await _review(
        () => showDialog<bool>(
          context: _navigator.currentContext!,
          builder: (context) => AlertDialog(
            key: const ValueKey('map-change-dialog'),
            title: Text(title),
            content: Text(line),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Apply')),
              ),
            ],
          ),
        ),
      ) ==
      true;

  Future<Map<String, dynamic>> _awaitMapTask(
    Map<String, dynamic> started,
  ) async {
    final pending = showDialog<void>(
      context: _navigator.currentContext!,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(tr('Apply')),
        content: const SizedBox(
          height: 48,
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
    );
    try {
      return await _awaitTask('connections.apply', started);
    } finally {
      if (mounted) {
        Navigator.of(_navigator.currentContext!, rootNavigator: true).pop();
      }
      await pending;
    }
  }

  /// As after a drawn line: what the LLM could not do, and its slots.
  Future<void> _modelsLeft(Map<String, dynamic> result) async {
    await _refresh(refreshMap: true);
    if (!mounted) return;
    if ((result['context_failures'] as num? ?? 0) > 0) {
      ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Configuration saved; some model operations could not be completed.',
            ),
          ),
        ),
      );
    }
    await _syncSlots();
  }

  /// "Succeeded" with an Undo for exactly this apply: its token comes from the
  /// apply's result, never from _connectionUndo, which the background tuning
  /// may have replaced meanwhile (during the refresh before; Codex recheck).
  /// [warning] in its place when the apply could not do all (_choiceWarning);
  /// [keep]: after a message of its own (a window's), queued behind it.
  void _appliedMessage(String? undo, [String? warning, bool keep = false]) {
    final messenger = ScaffoldMessenger.of(_navigator.currentContext!);
    if (!keep) messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(warning ?? tr('Succeeded')),
        action: undo == null
            ? null
            : SnackBarAction(
                label: tr('Undo'),
                onPressed: () {
                  if (!_keysBlocked) unawaited(_undoConnection(token: undo));
                },
              ),
      ),
    );
  }

  /// An apply whose files were written while a local LLM's own model it
  /// moves could not follow (changed meanwhile, or not saved): connections
  /// apply's choice_failures. Its Undo is there all the same.
  String? _choiceWarning(Map<String, dynamic>? result) =>
      result?['reload_failed'] == true
      ? tr(
          'Files saved, but service definitions could not be reloaded. Undo is available.',
        )
      : (result?['choice_failures'] as num? ?? 0) > 0
      ? tr(
          "Applied, but the local LLM's own model stayed as it was: it changed meanwhile or could not be saved.",
        )
      : null;

  /// Undo of an apply with the token of that apply (a result card, a message):
  /// never "the last one", so a later apply's token is never the one undone
  /// (Codex recheck). Required, so no caller can forget it.
  Future<bool> _undoConnection({
    bool refresh = true,
    required String? token,
  }) async {
    if (token == null) return false;
    setState(() => _busy = true);
    try {
      final result = await _client.connectionsUndo(undo: token);
      if (_connectionUndo == token) _connectionUndo = null;
      _mapStale = true;
      if (mounted) {
        ScaffoldMessenger.of(_navigator.currentContext!).showSnackBar(
          SnackBar(
            content: Text(
              [
                '${tr('Restored files')}: ${(result['restored'] as List).length}',
                if (result['reload_failed'] == true)
                  tr(
                    'Files restored, but service definitions could not be reloaded.',
                  ),
                // The local LLM's own model stays with an agent file that
                // could not be put back (connections.undo choice_failures).
                if ((result['choice_failures'] as num? ?? 0) > 0)
                  tr(
                    "The local LLM's own model was not put back: a file or the model changed since.",
                  ),
              ].join('\n'),
            ),
          ),
        );
      }
      if (refresh) await _refresh();
      return true;
    } catch (_) {
      _actionFailed();
      return false;
    }
  }

  Future<void> _removeModel(String key, String model) async {
    setState(() => _busy = true);
    try {
      final preview = await _client.modelsRemovePreview(key: key, model: model);
      if (!mounted ||
          !await _cardReview(
            tr('Remove model'),
            (yes, no) => ModelRemovalReview(
              preview: preview,
              tr: tr,
              onConfirm: yes,
              onCancel: no,
            ),
          )) {
        return;
      }
      setState(() => _taskActive = true);
      final started = await _client.modelsRemoveApply(
        removal: preview['removal'],
      );
      if (!mounted) return;
      await _runTask(
        operation: 'models.remove',
        params: const {},
        existingTask: started['task'] as String,
        title: tr('Remove model'),
      );
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _taskActive = false;
        });
      }
    }
  }

  Map<String, List<Map<String, dynamic>>> _missingModelsByRuntime() {
    final nodes = {
      for (final n in (_mapGraph['nodes'] as List? ?? const []))
        if (n is Map) '${n['id']}': n,
    };
    final edges = (_mapGraph['edges'] as List? ?? const []).whereType<Map>();
    final out = <String, List<Map<String, dynamic>>>{};
    for (final node in nodes.values) {
      if (node['kind'] != 'model' || node['status'] != 'missing') continue;
      final id = '${node['id']}';
      if (!id.startsWith('model:runtime:')) continue;
      final parts = id.split(':');
      if (parts.length < 4) continue;
      final key = parts[2];
      final agents = [
        for (final e in edges)
          if (e['kind'] == 'default' && e['target'] == id)
            '${nodes[e['source']]?['label'] ?? e['source']}',
      ];
      out.putIfAbsent(key, () => []).add({
        'id': id,
        'label': '${node['label'] ?? parts.sublist(3).join(':')}',
        'agents': agents,
      });
    }
    return out;
  }

  Future<void> _openGroups({int category = 1, bool fromGuide = false}) async {
    if (_busy) return;
    _guideReturn = fromGuide;
    _guideFrom = null; // the group page opened here returns to the guide
    setState(() {
      _focusCategory = category;
      _showMap = true;
      _showGuide = false;
      _showConnections = false;
      _showProviders = false;
      _showSettings = false;
      _visibleTerminal = null;
    });
    await _refresh();
    if (!_detectionComplete) unawaited(_detectSetup());
  }

  Future<void> _detectSetup({bool enableFound = false}) async {
    if (_setupDetecting) return;
    final revision = _setupRevision;
    final progress = _welcome
        ? Timer(const Duration(milliseconds: 700), () {
            if (mounted && revision == _setupRevision && _welcome) {
              setState(() => _showSetupProgress = true);
            }
          })
        : null;
    setState(() {
      _setupDetecting = true;
      _setupDetectionFailed = false;
    });
    try {
      final started = await _client.setupDetect();
      while (mounted && revision == _setupRevision) {
        final status = await _client.tasksStatus(
          task: started['task'] as String,
        );
        if (status['state'] == 'done') {
          final result = status['result'] as Map<String, dynamic>;
          _detectionComplete = true;
          setState(
            () => _setupDetected = (result['installed'] as List)
                .cast<String>()
                .toSet(),
          );
          if (enableFound || _welcome) {
            setState(() => _enablingDetected = true);
            await _enableFound();
          }
          return;
        }
        if (status['state'] != 'running') throw StateError('Detection failed');
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    } catch (_) {
      if (mounted && revision == _setupRevision) {
        setState(() => _setupDetectionFailed = true);
      }
    } finally {
      progress?.cancel();
      if (mounted && revision == _setupRevision) {
        setState(() {
          _setupDetecting = false;
          _showSetupProgress = false;
          _enablingDetected = false;
        });
      }
    }
  }

  /// At startup, including first setup: every agent, local LLM and online
  /// provider found on this PC is put on the map, its add-on switched on;
  /// the core leaves the ones the user switched off alone.
  Future<void> _enableFound() async {
    if (_setupDetected.isEmpty || !mounted) return;
    final off = {
      for (final i in _addons)
        if (i['enabled'] != true) i['id'] as String,
    };
    final ids = _setupDetected.intersection(off).toList()..sort();
    if (ids.isEmpty) return;
    while (mounted && _busy) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!mounted) return;
    try {
      final result = await _client.addonsEnableFound(ids: ids);
      if (!mounted || (result['switched_on'] as List? ?? const []).isEmpty) {
        return;
      }
      _mapStale = true;
      await _refresh();
    } catch (_) {
      if (_welcome) rethrow;
      // A rule that refuses it, or an installation running: the found ones
      // stay in the column's "found on this PC", as before.
    }
  }

  Future<void> _finishSetup(List<String>? selected) async {
    if (_busy) return;
    // A running agent's add-on left out would be switched off: it waits.
    final held = selected == null
        ? null
        : _lockedAddons.keys
              .where(
                (id) =>
                    !selected.contains(id) &&
                    _addons.any((i) => i['id'] == id && i['enabled'] == true),
              )
              .firstOrNull;
    if (held != null) return _addonsLocked(held);
    final before = _addons
        .where((i) => i['enabled'] == true)
        .map((i) => i['id'] as String)
        .toList();
    final enabled = selected == null
        ? null
        : <String>{
            ...selected,
            ..._addons
                .where((i) => i['kind'] != 'agent' && i['enabled'] == true)
                .map((i) => i['id'] as String),
          }.toList();
    setState(() => _busy = true);
    try {
      if (enabled == null) {
        await _client.setupLater();
      } else {
        _mapStale = true;
        // Found here but left unticked: switched off, and so never switched
        // on again at the start (addons.enable_found).
        await _client.setupApply(
          enabled: enabled,
          declined: _setupDetected.difference(enabled.toSet()).toList()..sort(),
        );
      }
      if (!mounted) return;
      setState(() {
        _welcome = false;
        _focusCategory = null;
        _showGuide = false;
        _showMap = true;
      });
      await _refresh();
      if (enabled != null) {
        _offerAddonUndo(() async {
          await _client.setupApply(enabled: before);
          await _refresh();
        });
      }
    } catch (_) {
      _actionFailed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh({bool? refreshMap}) async {
    if (!mounted) return;
    final settingsRevision = _settingsRevision;
    setState(() => _busy = true);
    try {
      final snapshot = await _client.appSnapshot();
      final connections = _showConnections
          ? await _client.connectionsSnapshot(command: _connectionCommand)
          : null;
      final providerData = _showProviders
          ? await _client.providersSnapshot()
          : null;
      final firstSnapshot = !_startupChecked;
      final openSetup = firstSnapshot && snapshot['setup_needed'] == true;
      final addons = await _client.addonsList();
      final helperCheck = _helperCheck;
      var smartHelpers = _smartHelpers;
      try {
        final smart = await _client.mapSmartHelpers();
        smartHelpers = (smart['helpers'] as List? ?? const [])
            .cast<Map<String, dynamic>>();
      } catch (_) {
        // Smart cards stay hidden when no helper route is available.
      }
      // The start tab, once, before the first map scan: a start on Projects
      // defers it, and the window never flashes the map first.
      var tab = _mainTab;
      final decide = !_tabDecided;
      if (decide) {
        final setupNeeded = snapshot['setup_needed'] == true;
        final saved = (snapshot['settings'] as Map?)?['main_tab'];
        Map<String, dynamic>? summary;
        if (!setupNeeded && MainTab.fromCode(saved) == null) {
          try {
            summary = await _client.featuresSummary().timeout(
              const Duration(seconds: 3),
            );
          } catch (_) {
            // Not in time: the AI Map; a late answer switches nothing.
          }
        }
        tab = startTab(
          setupNeeded: setupNeeded,
          saved: saved,
          summary: summary,
        );
        if (summary != null) _projectSummary = summary;
      }
      final mapVisible =
          tab == MainTab.map &&
          _showMap &&
          !_showSettings &&
          !_showGuide &&
          !_showProviders &&
          !_showConnections &&
          _visibleTerminal == null;
      final graph =
          (refreshMap ?? (mapVisible && _card == null && _browser == null))
          ? await _freshMap()
          : _graph;
      if (graph != _graph) {
        _nextMapScan = null;
        _mapStale = false;
      }
      final selected = _selected;
      final info = selected == null
          ? null
          : await _client.agentsDetails(command: selected);
      final setting = snapshot['language'] as String? ?? 'auto';
      var language = setting == 'auto'
          ? WidgetsBinding.instance.platformDispatcher.locale.languageCode
          : setting;
      if (![
        'en',
        'de',
        'es',
        'fr',
        'it',
        'nl',
        'pl',
        'pt',
      ].contains(language)) {
        language = 'en';
      }
      final raw = await rootBundle.loadString(
        'assets/translations/$language.json',
      );
      final strings = Map<String, String>.from(jsonDecode(raw) as Map);
      if (!mounted || settingsRevision != _settingsRevision) return;
      setState(() {
        _snapshot = snapshot;
        if (decide) {
          _mainTab = tab;
          _savedTab = MainTab.fromCode(
            (snapshot['settings'] as Map?)?['main_tab'],
          );
          _tabDecided = true;
        }
        if (!_helperLoaded) {
          smartHelperChosen.value =
              (snapshot['settings'] as Map?)?['smart_helper'] as String?;
          _helperLoaded = true;
        }
        if (connections != null) _connections = connections;
        if (providerData != null) _providers = providerData;
        _startupChecked = true;
        if (openSetup) {
          _welcome = true;
          _focusCategory = 1;
          _showMap = true;
          _setupRevision++;
        }
        _addons = (addons['addons'] as List).cast<Map<String, dynamic>>();
        if (_helperCheck == helperCheck) _smartHelpers = smartHelpers;
        _graph = graph;
        if (_selected == selected) _agentInfo = info;
        _strings = strings;
        if (selected != null && info != null) {
          unawaited(_refreshUsage(selected));
        }
        _locale = Locale(language);
        _busy = false;
        _failed = false;
      });
      if (Platform.isWindows) {
        final ts = TrayStrings(language);
        unawaited(
          WindowsTrayClient.defaultClient.setLabels(
            open: '${ts.tr('Open')} – Maprisma',
            quit: ts.tr('Quit'),
          ),
        );
      }
      if (firstSnapshot) {
        unawaited(_historyImport.collect(_client, auto: true));
        unawaited(_detectSetup(enableFound: true));
        unawaited(_loadJobs());
        unawaited(_checkHealth());
        unawaited(_checkUpdates());
        unawaited(_checkMcp());
        // After the other start-up checks: the core runs at most four
        // tasks at once (task 029 review).
        _scheduleAutoTune();
        _mcpTimer ??= Timer.periodic(
          const Duration(hours: 1),
          (_) => unawaited(_checkMcp()),
        );
        if (!_welcome) _quietCatalog = _quietAddonCatalog();
        unawaited(_lookForNewApps());
        // Settings › Costs: a desktop notification when a plan limit turns red.
        _usageTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
          unawaited(_loadUsageBoxes());
          unawaited(_loadTraffic());
        });
        _limitsTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
          if (_backend?.isConnected == true) {
            // The records behind them too, those due (at most every ten
            // minutes each), in the background: then the badges again.
            if (!_usage.running) {
              unawaited(
                _sweepUsage().then((renewed) {
                  if (renewed && mounted) unawaited(_loadBadges());
                }),
              );
            }
            unawaited(_loadBadges());
            unawaited(_loadGpu());
            unawaited(_client.limitsNotify().then((_) {}, onError: (_) {}));
          }
        });
        unawaited(_loadBadges());
        unawaited(_loadGpu());
        unawaited(_refreshAllUsage());
      }
      unawaited(_loadTraffic());
      unawaited(_loadAddonHints());
      unawaited(_loadFoundHints());
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  String get _themePreference =>
      _snapshot?['settings']['flutter_theme_mode'] as String? ?? 'system';
  String get _skinPreference => resolveAppSkin(
    (_snapshot?['settings'] as Map?)?[skinKey] as String?,
    globalSkin: _globalSkin?.value,
  );
  Map get _desktopTheme => _snapshot?['theme'] as Map? ?? const {};
  ThemeData _theme(Brightness brightness, double alpha) {
    final radius = cornerRadius(
      (_snapshot?['settings'] as Map?)?['corners'] as String?,
      _windowRounding,
    );
    return withWindowAlpha(
      applySkinToTheme(
        appTheme(
          brightness,
          mode: _themePreference,
          desktop: _desktopTheme,
          fonts: _snapshot?['fonts'] as Map?,
          radius: radius,
        ),
        _skinPreference,
        radius: radius,
      ),
      alpha,
    );
  }

  /// App windows (window_style.dart): the window's background alpha; the
  /// app rebuilds only when it changes.
  WindowStyleWatcher? _windowStyle;

  /// Settings › All Maprisma apps: global App Skin for apps set to Follow Maprisma.
  GlobalSkinWatcher? _globalSkin;

  /// The window's title bar is GTK's, not Flutter's: it takes the app's
  /// light or dark (COSMIC gives GTK apps no dark theme of their own).

  Map<String, Object>? _titleBarLook;

  /// GTK's title bar in the app's light or dark and its colours (the
  /// desktop theme's background and text), not the GTK theme's own.
  void _followTitleBar(ThemeData theme) {
    String hex(Color c) =>
        '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    final colors = theme.colorScheme;
    final look = {
      'dark': theme.brightness == Brightness.dark,
      'background': hex(colors.surface),
      'foreground': hex(colors.onSurface),
      'border': hex(windowBorderColor(colors)),
    };
    if (sameMapJson(_titleBarLook, look)) return;
    _titleBarLook = look;
    windowChannel.invokeMethod('titlebar', look).catchError((_) => null);
  }

  /// Hyprland's window rounding (window.rounding; the core reads it at most
  /// every 30 s), for Settings › Corners "Like windows".
  int? _windowRounding;

  Future<void> _projectAction(
    String method,
    String command,
    String? path,
  ) async {
    setState(() => _busy = true);
    try {
      await _backend!.call(method, {'command': command, 'path': path});
      await _refresh();
    } catch (_) {
      _actionFailed();
    }
  }

  @override
  void dispose() {
    _guide.dispose();
    _historyImport.dispose();
    _endAsideWait();
    _terminalKeys.dispose();
    _pageFocus.dispose();
    _projectsScope.dispose();
    _limitsTimer?.cancel();
    _usageTimer?.cancel();
    _mcpTimer?.cancel();
    _tuneTimer?.cancel();
    _blurHide?.cancel();
    widget.windowSizes?.flush();
    windowManager.removeListener(this);
    _liveTimer?.cancel();
    _windowStyle?.dispose();
    _globalSkin?.dispose();
    _mapLayoutTimer?.cancel();
    _startMenu.dispose();
    _aiTransform.dispose();
    _focusTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_shotKey);
    smartWindowsShown.removeListener(_smartWindowsChanged);
    smartHelperChosen.removeListener(_smartHelperChanged);
    for (final terminal in _terminals) {
      terminal.dispose();
    }
    if (_ownsUpdater) _updater.dispose();
    _backend?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A review from Ask AI ends with its last card: checked in every build.
    if (_asideWait != null && _cardsClear) _endAsideWait();
    _restoreProjectFocus();
    // One scan when the map is back and nothing else is running.
    if (_mapStale && _mapOnScreen && _browser == null && !_keysBlocked) {
      _mapStale = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refresh(refreshMap: true));
      });
    }
    final listenables = <Listenable>[?_windowStyle, ?_globalSkin];
    if (listenables.isEmpty) return _app(1);
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) => _app(_windowStyle?.value ?? 1),
    );
  }

  /// The header's actions (task 086): Legend and the map's Undo only on the
  /// AI Map; a narrow window moves Reports, Help, Settings and Refresh into
  /// a menu, so the tabs never wrap.
  List<Widget> _headerActions(bool narrow) {
    final onMap = _mainTab == MainTab.map;
    final pagesOff = _keysBlocked || _snapshot == null;
    return [
      if (_moveUndo != null && onMap)
        IconButton(
          key: const ValueKey('move-undo'),
          tooltip: tr('Undo'),
          icon: const Icon(Icons.undo),
          onPressed: _keysBlocked ? null : _undoMove,
        ),
      if (_healthReport != null || _healthCount > 0)
        IconButton(
          key: const ValueKey('problems-open'),
          tooltip: switch ('${_healthReport?['summary'] ?? ''}'.trim()) {
            '' => tr('Everything set up and working'),
            final s => s,
          },
          icon: SmartStatusIcon(level: _smartStatusData.overallLevel, size: 18),
          onPressed: _keysBlocked ? null : _openProblems,
        ),
      Builder(
        builder: (context) {
          final open = _keysBlocked || _busy || _snapshot == null
              ? null
              : () => _openAskAi();
          final icon = Icon(
            _smartHelpers.isEmpty
                ? Icons.auto_awesome_outlined
                : Icons.auto_awesome,
            size: 18,
          );
          return MediaQuery.sizeOf(context).width >= 900
              ? TextButton.icon(
                  key: const ValueKey('ask-ai-open'),
                  onPressed: open,
                  icon: icon,
                  label: Text(tr('Ask AI')),
                )
              : IconButton(
                  key: const ValueKey('ask-ai-open'),
                  onPressed: open,
                  icon: icon,
                  tooltip: tr('Ask AI'),
                );
        },
      ),
      if (_mapOnScreen && !narrow)
        IconButton(
          key: const ValueKey('live-open'),
          tooltip: "${tr('Live agents')} · Ctrl+Shift+L",
          onPressed: pagesOff ? null : _openLive,
          icon: const Icon(Icons.monitor_heart_outlined, size: 20),
        ),
      if (_mapOnScreen && !narrow)
        Builder(
          builder: (context) {
            final open =
                pagesOff || _showConnections && _connectionsOpen == 'discover'
                ? null
                : _openDiscover;
            const icon = Icon(Icons.explore_outlined, size: 19);
            return MediaQuery.sizeOf(context).width >= 1100
                ? TextButton.icon(
                    key: const ValueKey('discover-open'),
                    onPressed: open,
                    icon: icon,
                    label: Text(tr('Discover')),
                  )
                : IconButton(
                    key: const ValueKey('discover-open'),
                    onPressed: open,
                    icon: icon,
                    tooltip: tr('Discover'),
                  );
          },
        ),
      if (onMap)
        MapLegendButton(
          tr: tr,
          enabled: !_keysBlocked,
          levels: warnPercents(_snapshot?['settings'] as Map? ?? const {}),
        ),
      UpdateHeaderButton(
        updater: _updater,
        compact: narrow,
        language: _locale?.languageCode,
        onOpenSettings: _keysBlocked || _snapshot == null
            ? null
            : () => unawaited(_openSettingsSection('updates')),
      ),
      if (narrow)
        PopupMenuButton<String>(
          key: const ValueKey('header-more'),
          tooltip: tr('More'),
          enabled: !_keysBlocked,
          onSelected: (choice) {
            switch (choice) {
              case 'live':
                _openLive();
              case 'discover':
                _openDiscover();
              case 'desktop-clients':
                _openDesktopClients();
              case 'reports':
                _openReports();
              case 'help':
                _openHelp();
              case 'settings':
                _toggleSettings();
              case 'refresh':
                _retry();
            }
          },
          itemBuilder: (context) => [
            if (_mapOnScreen)
              PopupMenuItem(
                value: 'live',
                enabled: !pagesOff,
                child: Text(tr('Live agents')),
              ),
            if (_mapOnScreen)
              PopupMenuItem(
                value: 'discover',
                enabled: !pagesOff && _connectionsOpen != 'discover',
                child: Text(tr('Discover')),
              ),
            if (Platform.isLinux)
              PopupMenuItem(
                value: 'desktop-clients',
                enabled: !pagesOff && !_busy,
                child: Text(tr('Desktop apps')),
              ),
            PopupMenuItem(
              value: 'reports',
              enabled: !pagesOff,
              child: Text(tr(MaprismaFeatures.reports.title)),
            ),
            PopupMenuItem(
              value: 'help',
              enabled: !pagesOff,
              child: Text(tr('Help (F1)')),
            ),
            PopupMenuItem(
              value: 'settings',
              enabled: !pagesOff,
              child: Text(tr('Settings')),
            ),
            PopupMenuItem(value: 'refresh', child: Text(tr('Refresh'))),
          ],
        )
      else ...[
        if (Platform.isLinux)
          Builder(
            builder: (context) {
              final open = pagesOff || _busy ? null : _openDesktopClients;
              const key = ValueKey('desktop-clients');
              const icon = Icon(Icons.apps_outlined);
              return MediaQuery.sizeOf(context).width >= 1180
                  ? TextButton.icon(
                      key: key,
                      onPressed: open,
                      icon: icon,
                      label: Text(tr('Desktop apps')),
                    )
                  : IconButton(
                      key: key,
                      tooltip: tr('Desktop apps'),
                      icon: icon,
                      onPressed: open,
                    );
            },
          ),
        IconButton(
          key: const ValueKey('reports-open'),
          tooltip: tr(MaprismaFeatures.reports.title),
          icon: Icon(MaprismaFeatures.reports.icon),
          isSelected: _showReports,
          selectedIcon: const Icon(Icons.assessment),
          onPressed: _keysBlocked || _snapshot == null ? null : _openReports,
        ),
        IconButton(
          key: const ValueKey('help-open'),
          tooltip: tr('Help (F1)'),
          icon: const Icon(Icons.help_outline),
          onPressed: _keysBlocked || _snapshot == null ? null : _openHelp,
        ),
        IconButton(
          tooltip: tr('Settings'),
          icon: const Icon(Icons.settings_outlined),
          onPressed: _keysBlocked || _snapshot == null ? null : _toggleSettings,
        ),
        IconButton(
          tooltip: tr('Refresh'),
          onPressed: _keysBlocked ? null : _retry,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ];
  }

  Widget _app(double alpha) {
    return MaterialApp(
      title: 'Maprisma',
      navigatorKey: _navigator,
      // F1 opens Help, as in the GTK app.
      shortcuts: {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(
          LogicalKeyboardKey.keyL,
          control: true,
          shift: true,
        ): const _LiveIntent(),
        const SingleActivator(LogicalKeyboardKey.f1): const _HelpIntent(),
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            const _SettingsIntent(),
        const SingleActivator(LogicalKeyboardKey.f5): const _RefreshIntent(),
        const SingleActivator(LogicalKeyboardKey.equal, control: true):
            const _ZoomIntent(1.25),
        const SingleActivator(LogicalKeyboardKey.add, control: true):
            const _ZoomIntent(1.25),
        const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true):
            const _ZoomIntent(1.25),
        const SingleActivator(LogicalKeyboardKey.minus, control: true):
            const _ZoomIntent(0.8),
        const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true):
            const _ZoomIntent(0.8),
        const SingleActivator(LogicalKeyboardKey.digit0, control: true):
            const _ZoomIntent(0),
        const SingleActivator(LogicalKeyboardKey.numpad0, control: true):
            const _ZoomIntent(0),
        const SingleActivator(LogicalKeyboardKey.backspace):
            const _BackIntent(),
      },
      actions: {
        ...WidgetsApp.defaultActions,
        _LiveIntent: CallbackAction<_LiveIntent>(
          onInvoke: (_) {
            if (!_shortcutBlocked && _mapOnScreen) unawaited(_openLive());
            return null;
          },
        ),
        _HelpIntent: CallbackAction<_HelpIntent>(
          onInvoke: (_) {
            if (_showReports && !_shortcutBlocked) {
              unawaited(_reportsKey.currentState?.showHelp());
            } else if (!_shortcutBlocked && _snapshot != null) {
              _openHelp();
            }
            return null;
          },
        ),
        _SettingsIntent: CallbackAction<_SettingsIntent>(
          onInvoke: (_) {
            if (!_shortcutBlocked && _snapshot != null && !_showSettings) {
              _toggleSettings();
            }
            return null;
          },
        ),
        _RefreshIntent: CallbackAction<_RefreshIntent>(
          onInvoke: (_) {
            if (!_shortcutBlocked) _retry();
            return null;
          },
        ),
        _ZoomIntent: CallbackAction<_ZoomIntent>(
          onInvoke: (intent) {
            if (_mapOnScreen && !_shortcutBlocked) _zoom(intent.factor);
            return null;
          },
        ),
        // Esc (Flutter's dismiss key) and Backspace: back from a page; only
        // when nothing nearer took the key (and never while a modal dialog is open).
        DismissIntent: _BackAction<DismissIntent>(
          () =>
              !_modalRouteOpen &&
              ((_card?.closable ?? false) || _canGoBack || _canCloseTopLevel),
          () => (_card?.closable ?? false) ? _closeCard() : _backOrClose(),
        ),
        _EscIntent: _BackAction<_EscIntent>(
          () =>
              !_modalRouteOpen &&
              ((_card?.closable ?? false) || _canGoBack || _canCloseTopLevel),
          () => (_card?.closable ?? false) ? _closeCard() : _backOrClose(),
        ),
        _BackIntent: _BackAction<_BackIntent>(
          () => !_modalRouteOpen && _canGoBack,
          _goBack,
        ),
        _TabIntent: CallbackAction<_TabIntent>(
          onInvoke: (intent) {
            if (!_shortcutBlocked) unawaited(_selectTab(intent.tab));
            return null;
          },
        ),
      },
      debugShowCheckedModeBanner: false,
      locale: _locale,
      supportedLocales: const [
        Locale('en'),
        Locale('de'),
        Locale('es'),
        Locale('fr'),
        Locale('it'),
        Locale('nl'),
        Locale('pl'),
        Locale('pt'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: _theme(Brightness.light, alpha),
      darkTheme: _theme(Brightness.dark, alpha),
      themeMode: skinStyle(_skinPreference) != null
          ? ThemeMode.dark
          : appThemeMode(_themePreference, _desktopTheme),
      builder: (context, child) {
        _followTitleBar(Theme.of(context));
        return RepaintBoundary(
          key: _shotArea,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ?child,
              if (_welcome && _showSetupProgress)
                SetupProgress(
                  tr: tr,
                  enabling: _enablingDetected,
                  onClose: () => setState(() => _showSetupProgress = false),
                ),
            ],
          ),
        );
      },
      // Esc on the window's page: back from a page (the route's own dismiss
      // action would take it first); dialogs are routes of their own and keep
      // Esc as dismiss.
      home: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): _EscIntent(),
          SingleActivator(LogicalKeyboardKey.digit1, control: true): _TabIntent(
            MainTab.projects,
          ),
          SingleActivator(LogicalKeyboardKey.numpad1, control: true):
              _TabIntent(MainTab.projects),
          SingleActivator(LogicalKeyboardKey.digit2, control: true): _TabIntent(
            MainTab.map,
          ),
          SingleActivator(LogicalKeyboardKey.numpad2, control: true):
              _TabIntent(MainTab.map),
        },
        // The page holds the focus when nothing in it does, so its keys
        // pass through here (not part of Tab's order).
        child: Focus(
          focusNode: _pageFocus,
          autofocus: true,
          skipTraversal: true,
          child: Scaffold(
            appBar: AppBar(
              titleSpacing: 8,
              title: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: MainTabs(
                    selected: _mainTab,
                    summary: _projectSummary,
                    tr: tr,
                    compact: MediaQuery.sizeOf(context).width < 760,
                    onSelect: _keysBlocked || _snapshot == null
                        ? null
                        : (tab) => unawaited(_selectTab(tab)),
                  ),
                ),
              ),
              actions: _headerActions(MediaQuery.sizeOf(context).width < 760),
            ),
            body: Column(
              children: [
                if (_busy && _taskActive && _card == null && _reviewDepth == 0)
                  const LinearProgressIndicator(),
                if (_snapshot?['migration_error'] != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(
                            'Your Asterism settings could not be copied. Maprisma starts with its default settings.',
                          ),
                        ),
                        const SizedBox(height: 8),
                        SelectableText(_snapshot!['migration_error'] as String),
                      ],
                    ),
                  ),
                if (_failed)
                  MaterialBanner(
                    content: Text(
                      tr('The application service could not be reached.'),
                    ),
                    actions: [
                      TextButton(
                        onPressed: _busy ? null : _retry,
                        child: Text(tr('Refresh')),
                      ),
                    ],
                  ),
                if (_welcome && !_pageOpen && _mainTab == MainTab.map)
                  MapWelcome(
                    tr: tr,
                    busy: _keysBlocked,
                    skipSearch: _skipWelcomeSearch,
                    searched: _system['search_done'] == true,
                    onLook: _openExisting,
                    onSkip: () => setState(() => _skipWelcomeSearch = true),
                    onAgents: () => _openGroups(),
                    onFirstAgent: _openGuide,
                    onExplore: () => _finishSetup(null),
                    uses: _uses,
                    onAction: _chosenAction,
                  ),
                if (!_showReports &&
                    _mainTab == MainTab.map &&
                    _terminals.isNotEmpty &&
                    (_snapshot?['settings'] as Map?)?['terminal_tabs'] != false)
                  TerminalTabs(
                    tabs: [
                      for (final terminal in _terminals)
                        (
                          _terminalName(terminal),
                          terminal.ended
                              ? 'ended'
                              : ((_graph?['activity']
                                            as Map?)?[terminal.command]
                                        as Map?)?['working'] ==
                                    true
                              ? 'working'
                              : 'running',
                        ),
                    ],
                    current: _visibleTerminal == null
                        ? null
                        : _terminals.indexOf(_visibleTerminal!),
                    tr: tr,
                    // The click took the keyboard to the tab; showing gives it back.
                    onSelect: (i) => _showTerminal(_terminals[i]),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_browser != null)
                            ExcludeFocus(
                              key: const ValueKey('browser-slot'),
                              excluding: _card != null || _askOpen,
                              child: _viewHost(
                                'Download model',
                                ModelBrowser(
                                  hosted: true,
                                  runtime: _browser!,
                                  hardware: _browserHardware,
                                  onAsk: _askAboutModel,
                                  tr: tr,
                                  onOperation: _providerOperation,
                                  onClose: () =>
                                      setState(() => _browser = null),
                                ),
                                () => setState(() => _browser = null),
                              ),
                            ),
                          // The Projects tab keeps its page while Settings,
                          // Reports or Help lie over it (its return point).
                          if (_mainTab == MainTab.projects)
                            RetainedTaskView(
                              key: const ValueKey('projects-slot'),
                              visible: _showProjectCenter,
                              focusable:
                                  _card == null && _visibleTerminal == null,
                              child: FocusScope(
                                node: _projectsScope,
                                child: AiProjectCenterPage(
                                  key: _projectCenterKey,
                                  onCall: (operation, params) {
                                    final refresh =
                                        operation == 'list' && _projectRefresh;
                                    if (refresh) _projectRefresh = false;
                                    return _client.featuresCall(
                                      plugin: MaprismaFeatures.projectCenter.id,
                                      operation: operation,
                                      params: params,
                                      refresh: refresh ? true : null,
                                    );
                                  },
                                  tr: tr,
                                  onBoard: _backToBoard,
                                  onReplay: Platform.isLinux ? _replay : null,
                                  agent: _projectAgent,
                                  onClearAgent: () =>
                                      setState(() => _projectAgent = null),
                                  onShowOnMap: _showOnMap,
                                  onFixOnMap: _revealOnMap,
                                  active:
                                      _showProjectCenter &&
                                      _visibleTerminal == null &&
                                      _windowFocused &&
                                      !_keysBlocked,
                                ),
                              ),
                            ),
                          if (!_tabDecided && _snapshot == null && !_failed)
                            const Center(
                              key: ValueKey('start-loading'),
                              child: CircularProgressIndicator(),
                            ),
                          if ((_hasTaskView || _browser == null) &&
                              (_tabDecided || _failed))
                            RetainedTaskView(
                              key: const ValueKey('view-slot'),
                              visible: _browser == null && !_showProjectCenter,
                              focusable:
                                  _card == null && _visibleTerminal == null,
                              child: _showReports
                                  ? ReportsPage(
                                      key: _reportsKey,
                                      historyImport: _historyImport,
                                      client: _client,
                                      tr: tr,
                                      tab: _reportsTab,
                                      onTab: (tab) =>
                                          setState(() => _reportsTab = tab),
                                      onBack: _goBack,
                                      settings:
                                          _snapshot?['settings']
                                              as Map<String, dynamic>? ??
                                          const {},
                                      onUpdate: _updateSettings,
                                      // Topic summaries: the chosen local
                                      // helper, on only once approved.
                                      topicsHelperId:
                                          _helpers?['chosen_id'] as String?,
                                      topicsHelperLabel:
                                          '${_helpers?['chosen_label'] ?? ''}',
                                      active: _windowFocused && !_keysBlocked,
                                    )
                                  : _showGuide
                                  ? _viewHost(
                                      'Your first agent',
                                      AnimatedBuilder(
                                        animation: _guide,
                                        builder: (context, _) => FirstAgentView(
                                          hosted: true,
                                          data: _guide.data,
                                          busy: _busy,
                                          loading: _guide.loading,
                                          errorKey: _guide.errorKey,
                                          onRetry: _retryGuide,
                                          onFinish: _finishGuide,
                                          tr: tr,
                                          onChoose: _chooseGuide,
                                          onAction: _guideAction,
                                          onStarter: _downloadStarter,
                                          onBack: _leaveGuide,
                                          onRefresh: _refreshGuide,
                                        ),
                                      ),
                                      _leaveGuide,
                                    )
                                  : _showConnections &&
                                        _connectionsOpen == 'discover'
                                  ? _discover()
                                  : _showConnections
                                  ? _viewHost(
                                      'Connections',
                                      ConnectionsView(
                                        onDiscover: _openDiscover,
                                        hosted: true,
                                        data: _connections,
                                        busy: _busy,
                                        tr: tr,
                                        onPreview: _connectionPreview,
                                        onAuthorPreview: (params) =>
                                            _connectionPreview(
                                              params,
                                              author: true,
                                            ),
                                        onCatalogTask: _quietTask,
                                        onCall: (method, params) =>
                                            _backend!.call(method, params),
                                        onSkillPreview: (params) =>
                                            _connectionPreview(
                                              params,
                                              method: 'skills.web_preview',
                                            ),
                                        onCatalogPreview: (params) =>
                                            _connectionPreview(
                                              params,
                                              method: 'mcp.option_preview',
                                            ),
                                        showFound: _showFound,
                                        open: _connectionsOpen,
                                        onFoundChanged: _loadFoundHints,
                                        onUpdatePreview: (params) async {
                                          await _connectionPreview(
                                            params,
                                            method: 'found.update_preview',
                                          );
                                          await _lookForNewApps();
                                        },
                                        onBack: () {
                                          setState(() {
                                            _showConnections = false;
                                            _showFound = false;
                                            _connectionsOpen = null;
                                          });
                                          _backToGuideIfFromIt();
                                        },
                                        // The last change, as this page
                                        // shows it now (redrawn when it
                                        // changes).
                                        onUndo: _connectionUndo == null
                                            ? null
                                            : (() {
                                                final undo = _connectionUndo;
                                                return () => _undoConnection(
                                                  token: undo,
                                                );
                                              })(),
                                      ),
                                      () {
                                        setState(() {
                                          _showConnections = false;
                                          _showFound = false;
                                          _connectionsOpen = null;
                                        });
                                        _backToGuideIfFromIt();
                                      },
                                    )
                                  : _showProviders
                                  ? _viewHost(
                                      'Providers and models',
                                      ProvidersView(
                                        hosted: true,
                                        data: _providers,
                                        busy: _busy,
                                        tr: tr,
                                        onInstall: (key) =>
                                            _installProgram('runtime', key),
                                        onMaintenance: Platform.isLinux
                                            ? (key, action) => _installProgram(
                                                'runtime',
                                                key,
                                                maintenance: action,
                                              )
                                            : null,
                                        onOperation: _providerOperation,
                                        onConfirm: (title, runtime) => _cardReview(
                                          title,
                                          (yes, no) => TaskReview(
                                            content: Text(
                                              tr(
                                                'This can interrupt agents using this provider.',
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: no,
                                                child: Text(tr('Cancel')),
                                              ),
                                              FilledButton(
                                                onPressed: yes,
                                                child: Text(tr('Continue')),
                                              ),
                                            ],
                                          ),
                                        ),
                                        onRemove: _removeModel,
                                        missingModels:
                                            _missingModelsByRuntime(),
                                        onDisconnectMissing:
                                            (runtimeId, modelId) => _mapEdit({
                                              'source': runtimeId,
                                              'target': null,
                                              'edge': {
                                                'source': runtimeId,
                                                'target': modelId,
                                                'kind': 'serves',
                                              },
                                            }),
                                        onPerformance: _performance,
                                        onDiagnostics: _providerDiagnostics,
                                        onCall: (method, params) =>
                                            _backend!.call(method, params),
                                        onBrowse: _browseModels,
                                        onDiscover: _openExisting,
                                        onBack: () {
                                          setState(
                                            () => _showProviders = false,
                                          );
                                          _backToGuideIfFromIt();
                                        },
                                      ),
                                      () {
                                        setState(() => _showProviders = false);
                                        _backToGuideIfFromIt();
                                      },
                                    )
                                  : _showSettings && _snapshot != null
                                  ? SettingsView(
                                      onOpenReports: () =>
                                          _openReports(log: true),
                                      onRules: _openRules,
                                      settings: {
                                        ...(_snapshot!['settings']
                                            as Map<String, dynamic>),
                                        'flutter_map_layout':
                                            ?_mapLayoutOverride,
                                      },
                                      onMapLayout: (change) {
                                        if (!mounted) return;
                                        final latest =
                                            _mapLayoutOverride ??
                                            (_snapshot!['settings']['flutter_map_layout']
                                                    as Map<String, dynamic>? ??
                                                const {});
                                        setState(
                                          () => _saveMapLayout(change(latest)),
                                        );
                                      },
                                      busy: _busy,
                                      tr: tr,
                                      onUpdate: _updateSettings,
                                      desktopTheme: _desktopTheme,
                                      checkers: [
                                        for (final h
                                            in (_system['helpers'] as List? ??
                                                []))
                                          if (h is Map && h['check'] == true) h,
                                      ],
                                      helpers: _helpers,
                                      mcpChecks: _mcpChecks,
                                      mcpChecking: _mcpChecking,
                                      onCheckMcp: () => _checkMcp(force: true),
                                      changes: _changes,
                                      windowRounding: _windowRounding,
                                      popupAvailable: popupAvailable(
                                        _desktopName,
                                      ),
                                      onUndoChange: _undoChange,
                                      unitName: _shortName == null
                                          ? ''
                                          : '$_shortName-providers.service',
                                      client: _client,
                                      section: _settingsSection,
                                      askHelpers: _smartHelpers,
                                      askHelper:
                                          smartHelperChosen.value ??
                                          _sessionHelper,
                                      checkingAskHelpers:
                                          _checkingAskHelpers || !_helperLoaded,
                                      askHelpersFailed: _askHelpersFailed,
                                      onRetryHelper: () {
                                        unawaited(_loadHelpers());
                                        unawaited(_checkAskHelpers());
                                      },
                                      onOpenAskAi: () => _openAskAi(),
                                      onSetUpLocal: () {
                                        _returnToQuestion = false;
                                        setState(() => _showSettings = false);
                                        _healthAction(['models']);
                                      },
                                      updater: _updater,
                                      language: _locale?.languageCode,
                                      onBack: _backFromSettings,
                                    )
                                  : _showMap && _graph != null
                                  ? AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      child: _focusCategory == null
                                          ? _withInspector(
                                              AgentMap(
                                                key: const ValueKey('ai-map'),
                                                graph: _mapGraph,
                                                onEdit: _mapEdit,
                                                lightFps:
                                                    _snapshot!['settings']['map_light_fps']
                                                        as int? ??
                                                    20,
                                                selection: _mapSelection,
                                                controls: _mapControls,
                                                staticState: (
                                                  _snapshot,
                                                  _busy,
                                                  _strings,
                                                  _terminals
                                                      .map(
                                                        (t) =>
                                                            '${t.id}:${t.ended}',
                                                      )
                                                      .join(','),
                                                ),
                                                savedLayout:
                                                    _mapLayoutOverride ??
                                                    (_snapshot!['settings']['flutter_map_layout']
                                                            as Map<
                                                              String,
                                                              dynamic
                                                            >? ??
                                                        {}),
                                                onLayout: _saveMapLayout,
                                                animate: effectiveMapAnimate(
                                                  _snapshot!['settings'] as Map,
                                                  focused: _windowFocused,
                                                ),
                                                controller: _aiTransform,
                                                layers:
                                                    (_snapshot!['settings']['map_layers']
                                                            as List?)
                                                        ?.cast<String>(),
                                                onLayers: (layers) =>
                                                    _updateSettings({
                                                      'map_layers': layers,
                                                    }),
                                                focusedNode: _aiFocus,
                                                // Only on the AI Map shown.
                                                reveal: _mainTab == MainTab.map
                                                    ? _mapReveal
                                                    : null,
                                                onRevealed: _mapRevealed,
                                                usedIn: {
                                                  for (final e
                                                      in ((_projectSummary['by_agent']
                                                                  as Map?) ??
                                                              const {})
                                                          .entries)
                                                    if (e.value is int)
                                                      '${e.key}':
                                                          e.value as int,
                                                },
                                                onUsedIn: _projectsForAgent,
                                                onNode: _aiNode,
                                                tr: tr,
                                                onAgent: _selectAgent,
                                                onSubagents: _openSubagents,
                                                onNodeMenu: _nodeMenu,
                                                onNodeAsk: (node) => _openAskAi(
                                                  null,
                                                  tr(
                                                    'Tell me about {0}',
                                                  ).replaceAll(
                                                    '{0}',
                                                    "${node['label']}",
                                                  ),
                                                ),
                                                onNodeUpdate: _mapUpdate,
                                                groups: MapGroup.fromGraph(
                                                  _mapGraph,
                                                  const [
                                                    'MCP servers and skills',
                                                    'Agents',
                                                    'Providers',
                                                    'Models',
                                                  ],
                                                  found: _groupFound,
                                                  available: _groupAvailable,
                                                ),
                                                onExpandGroup: (col) =>
                                                    setState(() {
                                                      // Opened from the map, not
                                                      // by the guide.
                                                      _guideReturn = false;
                                                      _inspected = null;
                                                      _inspection++;
                                                      _focusCategory = col;
                                                    }),
                                                onMissing: _missingAction,
                                                onAdd: (kind, target) =>
                                                    _openAdd(kind, target),
                                                client: _maybeClient,
                                              ),
                                            )
                                          : _viewHost(
                                              const [
                                                'MCP servers and skills',
                                                'Agents',
                                                'Providers',
                                                'Models',
                                              ][_focusCategory!],
                                              _groupFocus(),
                                              _closeGroupFocus,
                                            ),
                                    )
                                  // The map's first scan, deferred by a
                                  // start on Projects: no agent list flash.
                                  : _showMap && !_failed && _tabDecided
                                  ? const Center(
                                      key: ValueKey('map-loading'),
                                      child: CircularProgressIndicator(),
                                    )
                                  : LayoutBuilder(
                                      builder: (context, constraints) {
                                        if (constraints.maxWidth < 800) {
                                          return _selected == null
                                              ? _agents()
                                              : _details();
                                        }
                                        return Row(
                                          children: [
                                            SizedBox(
                                              width: 310,
                                              child: _agents(),
                                            ),
                                            const VerticalDivider(width: 1),
                                            Expanded(child: _details()),
                                          ],
                                        );
                                      },
                                    ),
                            ),
                          ExcludeFocus(
                            excluding:
                                _card != null ||
                                (_visibleTerminal != null && _browser == null),
                            child: MapSmartCard(
                              key: const ValueKey('ask-ai-card'),
                              showBar: false,
                              column: _askColumn,
                              title:
                                  mapSmartColumns
                                      .where((c) => c.$1 == _askColumn)
                                      .firstOrNull
                                      ?.$2 ??
                                  'Agents',
                              open: _askOpen,
                              onToggle: () =>
                                  setState(() => _askOpen = !_askOpen),
                              onColumnChanged: (col) =>
                                  setState(() => _askColumn = col),
                              tr: tr,
                              helpers: _smartHelpers,
                              checkingHelpers:
                                  _checkingAskHelpers || !_helperLoaded,
                              helpersFailed: _askHelpersFailed,
                              onCheckHelpers: _checkAskHelpers,
                              onHelperSettings: _helperSettings,
                              onDefaultHelper: (command) =>
                                  _sessionHelper = command,
                              status: _smartStatusData,
                              statusTrigger: _smartStatusSeq,
                              promptTrigger: _askPromptSeq,
                              initialPrompt: _askInitialPrompt,
                              client: _maybeClient,
                              onProvider: _smartProvider,
                              onConfiguration: (candidate) => _smartProvider(
                                'provider_config',
                                '${candidate['key']}',
                                '${candidate['title']}',
                                prefill: candidate,
                              ),
                              onMenu: _smartMenu,
                              onSetupStep: _runSmartSetupStep,
                              suspendOverlay:
                                  _card != null ||
                                  _visibleTerminal != null ||
                                  (_browser != null && !_askOpen),
                              performancePage: _performancePage,
                              onTask: _smartTask,
                              onApplied: _onSmartApplied,
                            ),
                          ),
                          if (_card != null)
                            _host(_card!, _closeCard, overlay: true),
                          if (_visibleTerminal != null &&
                              _card == null &&
                              _browser == null)
                            OverlayWindow(
                              key: const ValueKey('terminal-overlay'),
                              child: AgentTerminalView(
                                session: _visibleTerminal!,
                                keys: _terminalKeys,
                                tr: tr,
                                onBack: () {
                                  final fromGuide = _guideTerminals.remove(
                                    _visibleTerminal,
                                  );
                                  _mapStale = true;
                                  setState(() => _visibleTerminal = null);
                                  if (fromGuide) {
                                    _guideReturn = true;
                                    _backToGuideIfFromIt();
                                  }
                                },
                                onStop: () => _stopTerminal(_visibleTerminal!),
                                onActivity: (instance) => _openAgentActivity(
                                  _visibleTerminal!.command,
                                  instance: instance,
                                ),
                                onScreenshot:
                                    (_snapshot?['settings']
                                            as Map?)?['screenshot_key'] ==
                                        false
                                    ? null
                                    : _takeShot,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> get _catalog =>
      (_snapshot?['agents'] as List? ?? []).cast<Map<String, dynamic>>();

  Widget _agents() => AgentListView(
    catalog: _catalog,
    search: _search,
    selected: _selected,
    busy: _busy,
    tr: tr,
    onSearch: (value) => setState(() => _search = value),
    onSelected: _selectAgent,
    onBack: _selected == null ? _goBack : null,
  );

  List<Map<String, dynamic>> _connectedItems() {
    final ids = {
      for (final edge in _graph?['edges'] as List? ?? const [])
        if (edge['source'] == 'agent:$_selected' &&
            (edge['kind'] == 'mcp' || edge['kind'] == 'skills'))
          edge['target'],
    };
    return [
      for (final node in _graph?['nodes'] as List? ?? const [])
        if (ids.contains(node['id'])) node as Map<String, dynamic>,
    ];
  }

  Widget _details() => AgentDetailsView(
    connectedItems: _connectedItems(),
    onItem: _itemDetails,
    catalog: _catalog,
    selected: _selected,
    projectsByAgent: _snapshot?['projects'] as Map? ?? {},
    busy: _busy,
    info: _agentInfo,
    tr: tr,
    onBack: _goBack,
    onStart: _start,
    onOllama:
        _selected != null && _offersAgentAction(_selected!, 'ollama_session')
        ? _startWithOllama
        : null,
    startMenu: _startMenu,
    onProjectAction: _projectAction,
    onSubagents: _openSubagents,
    onAction: _agentAction,
    onConnections: () => _guideAction(_selected ?? '', 'connections'),
    onSetup:
        _selected != null &&
            (_offersEffort(_selected!) ||
                setupProviders(_mapGraph, _selected!).isNotEmpty)
        ? _openAgentSetup
        : null,
    onCall: (method, params) => _backend!.call(method, params),
  );
}

class _LiveIntent extends Intent {
  const _LiveIntent();
}

class _HelpIntent extends Intent {
  const _HelpIntent();
}

class _SettingsIntent extends Intent {
  const _SettingsIntent();
}

class _RefreshIntent extends Intent {
  const _RefreshIntent();
}

class _ZoomIntent extends Intent {
  const _ZoomIntent(this.factor);

  /// 1.25 in, 0.8 out, 0 fit to window.
  final double factor;
}

/// Backspace: back from a page (never closes a dialog, unlike Esc).
class _BackIntent extends Intent {
  const _BackIntent();
}

/// Esc on the window's page: back from a page; on the main page in popup
/// mode it closes the popup.
class _TabIntent extends Intent {
  const _TabIntent(this.tab);
  final MainTab tab;
}

class _EscIntent extends Intent {
  const _EscIntent();
}

/// Back from a page; disabled (the key passes on) when there is no page.
class _BackAction<T extends Intent> extends Action<T> {
  _BackAction(this.enabled, this.back);
  final bool Function() enabled;
  final VoidCallback back;

  @override
  bool isEnabled(T intent) => enabled();

  @override
  bool consumesKey(T intent) => enabled();

  @override
  Object? invoke(T intent) {
    back();
    return null;
  }
}

/// After F12: where the picture went, and an optional note.
class _ShotNote extends StatefulWidget {
  const _ShotNote(this.path, this.tr);

  final String path;
  final String Function(String) tr;

  @override
  State<_ShotNote> createState() => _ShotNoteState();
}

class _ShotNoteState extends State<_ShotNote> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _note.text);

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    // Done, Enter, Esc and a click beside it all keep the text typed.
    return PopScope<String>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done();
      },
      child: AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText(
              tr('Screenshot saved: {0}').replaceAll('{0}', widget.path),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('screenshot-note'),
              controller: _note,
              autofocus: true,
              maxLength: screenshotNoteLimit,
              decoration: InputDecoration(
                labelText: tr('What is wrong? (optional)'),
                counterText: '',
              ),
              onSubmitted: (_) => _done(),
            ),
          ],
        ),
        actions: [TextButton(onPressed: _done, child: Text(tr('Done')))],
      ),
    );
  }
}

/// Scanning and light playback follow the same opt-in pause setting.
bool mapPaused(Map settings, {required bool focused}) =>
    !focused && settings['map_scan_pause_unfocused'] == true;

String effectiveMapAnimate(Map settings, {required bool focused}) {
  if (mapPaused(settings, focused: focused)) return 'off';
  return settings['map_animations'] as String? ?? 'all';
}
