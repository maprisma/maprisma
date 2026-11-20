import 'package:flutter/foundation.dart';

/// Presentation state for the existing guide read and route-selection calls.
/// A failed read never discards the last confirmed choice or checklist.
class FirstAgentController extends ChangeNotifier {
  FirstAgentController({required this.read, required this.saveChoice});

  final Future<Map<String, dynamic>> Function() read;
  final Future<void> Function(String route) saveChoice;
  Map<String, dynamic> data = const {};
  bool loading = false;
  String? errorKey;
  String? _retryRoute;
  int _revision = 0;
  bool _disposed = false;
  bool get choiceFailed => _retryRoute != null;

  Future<void> refresh({bool replace = false}) => _load(null, replace: replace);

  Future<void> choose(String route) => _load(route);

  Future<void> retry() => _load(_retryRoute);

  Future<void> _load(String? route, {bool replace = false}) async {
    if (_disposed || loading && !replace) return;
    final revision = ++_revision;
    loading = true;
    errorKey = null;
    _retryRoute = null;
    notifyListeners();
    var saving = route != null;
    bool current() => !_disposed && revision == _revision;
    try {
      if (route != null) {
        await saveChoice(route);
        if (!current()) return;
        data = {...data, 'selected': route};
        saving = false;
      }
      final result = await read();
      if (!current()) return;
      if (result['routes'] is! List ||
          (result['routes'] as List).any((item) => item is! Map)) {
        throw const FormatException('Invalid guide snapshot');
      }
      data = result;
    } catch (_) {
      if (!current()) return;
      _retryRoute = saving ? route : null;
      errorKey = saving
          ? 'Your setup choice could not be saved. Try again.'
          : 'Your setup could not be checked. Your last choices are kept.';
    } finally {
      if (current()) {
        loading = false;
        notifyListeners();
      }
    }
  }

  /// Ignore an outstanding read when leaving; it must not replace a later one.
  void cancelPending() {
    if (_disposed) return;
    _revision++;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    super.dispose();
  }
}
