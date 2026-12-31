// Plan-specified executable entry point.
// ignore_for_file: file_names
import 'dart:async';
import 'package:maprisma_core/src/private_probe.dart';
import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/windows_project_scheduler.dart';
import 'package:maprisma_core/src/features/project_schedule_run.dart';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/keyring.dart';
import 'package:maprisma_core/src/plan_worker.dart';
import 'package:maprisma_core/src/agent_progress.dart';
import 'package:maprisma_core/src/ai_activity_log.dart';
import 'package:maprisma_core/src/features/project_ipc.dart';
import 'package:maprisma_core/src/features/projects_mcp.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/provider_watch.dart';

// `worker`: one private plan or provider operation; `provider-watch`: the
// service that starts local LLMs with their agents.
Future<void> main(List<String> args) async {
  if (args.firstOrNull == '--private-probe') {
    exit(await privateProbeMain());
  }
  if (Platform.isWindows && args.firstOrNull == 'schedule-run') {
    if (args.length == 3) {
      try {
        final env = AppIdentity().childEnvironment()
          ..addAll(decodeWindowsScheduleEnvironment(args[2]));
        exitCode = await runScheduledProject([args[1]], environment: env);
      } on FormatException {
        exitCode = 2;
      }
    } else {
      exitCode = await runScheduledProject(args.sublist(1));
    }
    return;
  }
  if (args.isNotEmpty && args.first == '--keyring-exec') {
    exitCode = await KeyringCtl.exec(args.sublist(1));
    return;
  }
  if (args.isNotEmpty && args.first == 'worker') {
    exitCode = await runWorker(args.sublist(1));
    return;
  }
  if (args.isNotEmpty && args.first == 'provider-watch') {
    exitCode = await runProviderWatch(args.sublist(1));
    return;
  }
  if (args.firstOrNull == 'reports') {
    _reports(args.sublist(1));
    return;
  }
  if (args.firstOrNull == 'activity-log') {
    try {
      final options = <String, String>{};
      const keys = {
        '--format': 'format',
        '--from-day': 'from_day',
        '--through-day': 'through_day',
        '--cursor': 'cursor',
      };
      for (var i = 1; i < args.length; i += 2) {
        final key = keys[args[i]];
        if (key == null || options.containsKey(key) || i + 1 >= args.length) {
          throw const FormatException();
        }
        options[key] = args[i + 1];
      }
      final format = options.remove('format') ?? 'text';
      final cursor = options.remove('cursor');
      if (format != 'text' && format != 'json') throw const FormatException();
      final service = CoreService(migrate: false);
      try {
        final report = await service.dispatchAsync('activitylog.report', {
          ...options,
          if (cursor != null) 'cursor': int.parse(cursor),
        });
        stdout.writeln(formatActivityLog(report, json: format == 'json'));
      } finally {
        service.dispose();
      }
    } on FormatException {
      stderr.writeln(
        'Usage: maprisma-core activity-log [--format text|json] '
        '[--from-day YYYY-MM-DD] [--through-day YYYY-MM-DD] [--cursor N]',
      );
      exitCode = 64;
    }
    return;
  }
  if (args.firstOrNull == 'projects-mcp') {
    await _projectsMcp(args);
    return;
  }
  final activityMcp =
      args.length == 1 &&
      {'activity-mcp', 'activity-log-mcp'}.contains(args.single);
  if (args.isNotEmpty && !activityMcp) {
    stderr.writeln('Unknown subcommand');
    exitCode = 64;
    return;
  }
  final service = CoreService(migrate: !activityMcp);
  final frame = <int>[];
  var oversized = false;
  Future<void> reply() async {
    if (oversized) {
      stdout.writeln(
        jsonEncode({
          'id': null,
          'error': {'code': 'request_too_large'},
        }),
      );
    } else {
      try {
        if (activityMcp) {
          final response = await activityMcpReply(
            jsonDecode(utf8.decode(frame)),
            AgentProgress(ProviderScans(service.reads.files)),
            service.reads.catalog.adapters.map((a) => a.command).toSet(),
            savedReports: args.single == 'activity-log-mcp'
                ? (method, params) => service.dispatch(method, params)
                : null,
            logReport: args.single == 'activity-log-mcp'
                ? (params) =>
                      service.dispatchAsync('activitylog.report', params)
                : null,
          );
          if (response != null) stdout.writeln(jsonEncode(response));
        } else {
          stdout.writeln(await service.handleAsync(utf8.decode(frame)));
        }
      } on FormatException {
        stdout.writeln(
          jsonEncode({
            'id': null,
            'error': {'code': 'invalid_request'},
          }),
        );
      }
    }
    frame.clear();
    oversized = false;
  }

  await for (final chunk in stdin) {
    for (final byte in chunk) {
      if (byte == 10) {
        await reply();
      } else if (!oversized) {
        if (frame.length + 1 >= maxRequest) {
          frame.clear();
          oversized = true;
        } else {
          frame.add(byte);
        }
      }
    }
  }
  if (oversized || frame.isNotEmpty) await reply();
  // EOF: the controller is gone; feature cleanup is awaited before release.
  await service.close();
}

Future<void> _projectsMcp(List<String> args) async {
  final String? dataDir;
  try {
    dataDir = parseProjectsMcpArgs(args);
  } on FormatException {
    stderr.writeln('Usage: maprisma-core projects-mcp [--data-dir PATH]');
    exitCode = 64;
    return;
  }
  // Never auto-reconcile or auto-fire scheduled timer runs from an MCP session.
  final service = CoreService(
    migrate: false,
    projectDataDir: dataDir,
    projectSchedules: false,
  );
  final effectiveDataDir = dataDir ?? service.identity.dataDir;
  final activeCancels = <Object, ProjectsMcpCancel>{};
  final inFlight = <Future<void>>{};
  var shuttingDown = false;

  void writeJson(Map<String, Object?> payload) {
    if (shuttingDown) return;
    try {
      stdout.writeln(jsonEncode(payload));
    } on Object {
      // Peer closed stdout.
    }
  }

  void cancelAll() {
    for (final token in activeCancels.values.toList()) {
      token.cancel();
    }
  }

  final signals = <StreamSubscription<ProcessSignal>>[];
  for (final sig in [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ]) {
    try {
      signals.add(
        sig.watch().listen((_) {
          shuttingDown = true;
          cancelAll();
        }),
      );
    } on SignalException {
      // Unsupported on this platform.
    }
  }

  void dispatchLine(List<int> rawBytes, bool wasOversized) {
    if (wasOversized) {
      writeJson({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': -32600, 'message': 'Request too large'},
      });
      return;
    }
    final String text;
    try {
      text = utf8.decode(rawBytes).trim();
    } on FormatException {
      writeJson({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': -32700, 'message': 'Parse error'},
      });
      return;
    }
    if (text.isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      writeJson({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': -32700, 'message': 'Parse error'},
      });
      return;
    }
    if (decoded is Map &&
        decoded['jsonrpc'] == '2.0' &&
        !decoded.containsKey('id') &&
        decoded['method'] == 'notifications/cancelled') {
      final params = decoded['params'];
      if (params is Map && params.containsKey('requestId')) {
        activeCancels[params['requestId']]?.cancel();
      }
      return;
    }
    final reqId = decoded is Map ? decoded['id'] : null;
    final token = ProjectsMcpCancel();
    if (reqId is int || reqId is String) {
      activeCancels[reqId] = token;
    }
    late final Future<void> task;
    task = (() async {
      try {
        final response = await projectsMcpReply(decoded, (
          operation,
          params, {
          bool refresh = false,
        }) async {
          try {
            if (refresh) service.growDiscovery();
            return await service.projectCenterCall(
              operation,
              params,
              headless: true,
            );
          } on ServiceError catch (error) {
            if (error.code != 'project_center_busy') rethrow;
            try {
              return await ProjectIpcClient.call(
                effectiveDataDir,
                operation,
                params,
                refresh: refresh,
              );
            } on ProjectIpcUnavailable {
              throw error;
            }
          }
        }, cancelToken: token);
        if (response != null) writeJson(response);
      } on Object {
        writeJson({
          'jsonrpc': '2.0',
          'id': reqId is int || reqId is String ? reqId : null,
          'error': {'code': -32603, 'message': 'Internal error'},
        });
      } finally {
        if (reqId is int || reqId is String) {
          if (identical(activeCancels[reqId], token)) {
            activeCancels.remove(reqId);
          }
        }
        inFlight.remove(task);
      }
    })();
    inFlight.add(task);
  }

  final frame = <int>[];
  var oversized = false;
  try {
    await for (final chunk in stdin) {
      if (shuttingDown) break;
      for (final byte in chunk) {
        if (byte == 10) {
          final copy = List<int>.of(frame);
          final wasOversized = oversized;
          frame.clear();
          oversized = false;
          dispatchLine(copy, wasOversized);
        } else if (!oversized) {
          if (frame.length >= projectsMcpMaxLine) {
            frame.clear();
            oversized = true;
          } else {
            frame.add(byte);
          }
        }
      }
    }
    if (!shuttingDown && (oversized || frame.isNotEmpty)) {
      dispatchLine(List<int>.of(frame), oversized);
    }
    // Abort any waiting polls on EOF so shutdown is never delayed by projects_wait.
    cancelAll();
    if (inFlight.isNotEmpty) {
      await Future.wait(List<Future<void>>.of(inFlight));
    }
  } finally {
    shuttingDown = true;
    cancelAll();
    for (final sub in signals) {
      await sub.cancel();
    }
    await service.close();
  }
}

void _reports(List<String> args) {
  final service = CoreService(migrate: false);
  try {
    if (args.length == 1 && args.first == 'list') {
      int? cursor;
      do {
        final page = service.dispatch('reports.list', {'cursor': ?cursor});
        for (final row in page['reports'] as List) {
          stdout.writeln("${row['id']}\t${row['saved_at']}\t${row['title']}");
        }
        cursor = page['next_cursor'] as int?;
      } while (cursor != null);
      return;
    }
    final format = switch (args) {
      ['show', _] => 'text',
      ['export', _, '--format', 'text' || 'markdown' || 'json'] => args.last,
      _ => throw const FormatException(),
    };
    final id = int.parse(args[1]);
    if (id < 1) throw const FormatException();
    final result = service.dispatch('reports.get', {'id': id});
    stdout.writeln(
      formatTopicReport(result['report'] as Map<String, dynamic>, format),
    );
  } on FormatException {
    stderr.writeln(
      'Usage: maprisma-core reports list | show ID | export ID --format text|markdown|json',
    );
    exitCode = 64;
  } on ServiceError catch (error) {
    stderr.writeln(error.code);
    exitCode = 1;
  } finally {
    service.dispose();
  }
}
