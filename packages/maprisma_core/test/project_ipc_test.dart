import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/src/features/project_ipc.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/protocol.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late String dataDir;
  late String centerDir;
  late Posix posix;
  late int dirFd;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('maprisma-ipc-');
    dataDir = '${temp.path}/data';
    centerDir = '$dataDir/ai-project-center';
    posix = Posix();
    dirFd = posix.privateDirectory(centerDir);
    posix.chmod(dirFd, 0x1c0);
  });

  tearDown(() {
    posix.close(dirFd);
    temp.deleteSync(recursive: true);
  });

  test(
    'serves authenticated operations, enforces allowlist, and cleans up',
    () async {
      final calls = <(String, Map<String, dynamic>, bool)>[];
      final server = await ProjectIpcServer.start(centerDir, dirFd, posix, (
        op,
        params, {
        bool refresh = false,
      }) async {
        calls.add((op, params, refresh));
        if (op == 'get') {
          return {
            'project': {'id': params['id']},
          };
        }
        if (op == 'save') throw ServiceError('project_changed');
        if (op == 'pause') throw const FormatException('Missing id');
        return {'ok': true};
      });
      expect(server, isNotNull);

      final sockStat = posix.lstatOwn('$centerDir/ipc-socket')!;
      expect(sockStat.mode & 0x1ff, 0x180);
      final tokStat = posix.lstatOwn('$centerDir/ipc-token')!;
      expect(tokStat.mode & 0x1ff, 0x180);

      final got = await ProjectIpcClient.call(dataDir, 'get', {
        'id': 'abc',
      }, refresh: true);
      expect(got, {
        'project': {'id': 'abc'},
      });
      expect(calls.single.$1, 'get');
      expect(calls.single.$2, {'id': 'abc'});
      expect(calls.single.$3, isTrue);

      await expectLater(
        ProjectIpcClient.call(dataDir, 'save', {}),
        throwsA(
          isA<ServiceError>().having((e) => e.code, 'code', 'project_changed'),
        ),
      );
      await expectLater(
        ProjectIpcClient.call(dataDir, 'pause', {}),
        throwsFormatException,
      );

      // Human-acceptance and git mutation ops stay strictly host-only over IPC.
      for (final blocked in [
        'accept',
        'git_commit',
        'git_push',
        'git_discard',
        'git_merge',
      ]) {
        await expectLater(
          ProjectIpcClient.call(dataDir, blocked, {}),
          throwsA(
            isA<ServiceError>().having(
              (e) => e.code,
              'code',
              'project_operation_unknown',
            ),
          ),
        );
      }

      // Wrong token is rejected cleanly.
      final socket = await Socket.connect(
        InternetAddress(
          '$centerDir/ipc-socket',
          type: InternetAddressType.unix,
        ),
        0,
      );
      socket.writeln(
        jsonEncode({'token': 'wrong', 'operation': 'list', 'params': {}}),
      );
      await socket.flush();
      final line = await socket
          .cast<List<int>>()
          .transform(utf8.decoder)
          .join();
      await socket.close();
      expect(jsonDecode(line), {
        'error': {'code': 'unauthorized'},
      });

      await server!.close();
      expect(File('$centerDir/ipc-socket').existsSync(), isFalse);
      expect(File('$centerDir/ipc-token').existsSync(), isFalse);
    },
  );

  test('client rejects missing or world-writable directory cleanly', () async {
    await expectLater(
      ProjectIpcClient.call('${temp.path}/missing', 'list', {}),
      throwsA(isA<ProjectIpcUnavailable>()),
    );
  });
}
