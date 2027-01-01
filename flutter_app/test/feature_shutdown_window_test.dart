import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/backend.dart';
import 'package:maprisma/main.dart';

class _ClosingTransport implements ServiceTransport {
  _ClosingTransport({required this.connected});
  bool connected;
  bool refuseShutdown = true;
  int shutdowns = 0;

  /// The summaries to answer in turn; after them, a failing summary.
  List<Map<String, dynamic>>? summaries;

  @override
  bool get isConnected => connected;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    if (!connected) throw StateError('Disconnected fixture');
    if (method == 'features.summary') {
      final queue = summaries;
      if (queue == null) return {'running': 0, 'pausing': 0, 'connected': true};
      if (queue.isEmpty) throw BackendError('feature_disconnected');
      return queue.removeAt(0);
    }
    if (method == 'features.shutdown') {
      if (refuseShutdown) throw BackendError('project_still_pausing');
      return {'ok': true};
    }
    throw StateError('Unavailable fixture snapshot');
  }

  @override
  void dispose() {}

  @override
  Future<void> shutdown() async => shutdowns++;
}

void main() {
  setUp(() {
    // Exercise actual shutdown, independent of the Windows tray preference.
    const tray = MethodChannel('maprisma/tray');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      tray,
      (call) async => call.method == 'shouldHideOnClose' ? false : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(tray, null));
  });
  testWidgets('a disconnected backend cannot trap the app window open', (
    tester,
  ) async {
    var destroyed = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) async {
        if (call.method == 'destroy') destroyed = true;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        null,
      ),
    );
    final transport = _ClosingTransport(connected: false);
    await tester.pumpWidget(
      MaprismaApp(connectBackend: () async => Backend.fromTransport(transport)),
    );
    await tester.pumpAndSettle();
    final dynamic state = tester.state(find.byType(MaprismaApp));
    state.onWindowClose();
    await tester.pump(const Duration(milliseconds: 100));
    expect(destroyed, isTrue);
    expect(transport.shutdowns, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'unconfirmed live cleanup keeps the window open and can be retried',
    (tester) async {
      var destroyed = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async {
          if (call.method == 'destroy') destroyed = true;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          null,
        ),
      );
      final transport = _ClosingTransport(connected: true);
      final drained = Completer<void>();
      final shutdownsAtDrain = <int>[];
      await tester.pumpWidget(
        MaprismaApp(
          connectBackend: () async => Backend.fromTransport(transport),
          finishLinuxFrame: () {
            shutdownsAtDrain.add(transport.shutdowns);
            return drained.future;
          },
        ),
      );
      await tester.pumpAndSettle();
      final dynamic state = tester.state(find.byType(MaprismaApp));
      state.onWindowClose();
      await tester.pump(const Duration(milliseconds: 100));
      expect(destroyed, isFalse);
      expect(transport.shutdowns, 0);
      expect(shutdownsAtDrain, isEmpty);
      transport.refuseShutdown = false;
      state.onWindowClose();
      await tester.pump(const Duration(milliseconds: 100));
      expect(shutdownsAtDrain, [1]);
      expect(destroyed, isFalse);
      drained.complete();
      await tester.pump();
      expect(shutdownsAtDrain, [1, 1]);
      expect(destroyed, isTrue);
      expect(transport.shutdowns, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final stalls in [true, false]) {
    testWidgets(
      'a renderer that ${stalls ? "stalls" : "fails"} cannot trap close',
      (tester) async {
        var destroyed = false;
        const channel = MethodChannel('window_manager');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'destroy') destroyed = true;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final transport = _ClosingTransport(connected: false);
        final lateFrame = Completer<void>();
        var frames = 0;
        await tester.pumpWidget(
          MaprismaApp(
            connectBackend: () async => Backend.fromTransport(transport),
            finishLinuxFrame: () {
              frames++;
              if (stalls) return lateFrame.future;
              throw StateError('Renderer unavailable');
            },
          ),
        );
        await tester.pumpAndSettle();
        final dynamic state = tester.state(find.byType(MaprismaApp));
        state.onWindowClose();
        await tester.pump();
        expect(destroyed, !stalls);
        await tester.pump(const Duration(seconds: 2));
        expect(destroyed, isTrue);
        lateFrame.complete();
        await tester.pump();
        expect(frames, 1);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'a failed summary keeps the running agents for the close question',
    (tester) async {
      var destroyed = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async {
          if (call.method == 'destroy') destroyed = true;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          null,
        ),
      );
      final transport = _ClosingTransport(connected: true)
        ..refuseShutdown = false
        ..summaries = [
          {'running': 1, 'pausing': 0, 'connected': true},
        ];
      var draining = false;
      await tester.pumpWidget(
        MaprismaApp(
          connectBackend: () async => Backend.fromTransport(transport),
          finishLinuxFrame: () async {
            draining = true;
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      // The next poll fails: the backend is unreachable for a moment.
      await tester.pump(const Duration(seconds: 3));
      final dynamic state = tester.state(find.byType(MaprismaApp));
      state.onWindowClose();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Close Maprisma and stop its running agents?'),
        findsOneWidget,
      );
      expect(destroyed, isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(destroyed, isFalse);
      expect(draining, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
