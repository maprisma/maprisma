import 'package:maprisma_core/src/reports_sqlite.dart';

/// Seed a real database using the native library shipped with the desktop app.
void seedDatabase(String path, String sql) {
  final database = ReportsSqlite(path);
  try {
    database.exec(sql);
  } finally {
    database.close();
  }
}
