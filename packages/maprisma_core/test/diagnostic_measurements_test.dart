import 'package:maprisma_core/src/llama_tune.dart';
import 'package:maprisma_core/src/plan_worker.dart' show diagnosticMeasurements;
import 'package:test/test.dart';

void main() {
  test(
    'diagnostics only share speeds for the exact build and available models',
    () {
      final date = DateTime.utc(2026, 1, 1);
      final record = withMeasurement({}, {
        'mark': 'cuda /a version1',
        'build_path': '/an/internal/path',
        'build': 'cuda',
        'models': [
          {'name': 'test', 'pp': 382, 'tg': 53, 'ctx': 8192, 'ubatch': 128},
          {'name': 'removed', 'pp': 99, 'tg': 11},
          {'name': 'partial', 'pp': 47},
        ],
        'skipped': [
          {'name': 'bad', 'reason': 'not supported'},
        ],
      }, date);
      final names = ['test', 'bad', 'partial', 'new'];
      expect(diagnosticMeasurements(record, names, 'cuda /a version1'), {
        'measurements': [
          {
            'name': 'test',
            'pp': 382,
            'tg': 53,
            'ctx': 8192,
            'ubatch': 128,
            'date': date.toIso8601String(),
          },
        ],
        'skipped': [
          {'name': 'bad', 'reason': 'not supported'},
        ],
      });
      expect(diagnosticMeasurements(record, names, 'cuda /a version2'), {
        'measurements': [],
        'skipped': [],
      });
    },
  );
}
