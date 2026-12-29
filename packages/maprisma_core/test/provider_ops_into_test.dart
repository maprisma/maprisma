import 'package:maprisma_core/src/provider_ops.dart';
import 'package:test/test.dart';

void main() {
  test(
    'models.download accepts optional into folder and rejects traversal',
    () {
      expect(
        () => ProviderOps.validate('models.download', {
          'key': 'llamacpp',
          'repo': 'owner/repo',
          'file': 'model.gguf',
          'size': 123,
        }),
        returnsNormally,
      );
      expect(
        () => ProviderOps.validate('models.download', {
          'key': 'llamacpp',
          'repo': 'owner/repo',
          'file': 'model.gguf',
          'size': 123,
          'into': '/mnt/Data/Ai/Models/custom',
        }),
        returnsNormally,
      );
      expect(
        () => ProviderOps.validate('models.download', {
          'key': 'llamacpp',
          'repo': 'owner/repo',
          'file': 'model.gguf',
          'size': 123,
          'into': '/mnt/Data/../etc',
        }),
        throwsFormatException,
      );
      expect(
        () => ProviderOps.validate('models.download', {
          'key': 'llamacpp',
          'repo': 'owner/repo',
          'file': 'model.gguf',
          'size': 123,
          'into': 'relative/path',
        }),
        throwsFormatException,
      );
    },
  );
}
