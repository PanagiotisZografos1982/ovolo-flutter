import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'database_schema.dart';

/// Owns one connection. Share [database] and close it when all clients are done.
final class OvoloDatabase {
  OvoloDatabase._(this.database);

  static const fileName = 'ovolo.db';
  static const schemaVersion = 1;

  final Database database;

  static Future<OvoloDatabase> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final driver = factory ?? databaseFactory;
    final location = path ?? p.join(await driver.getDatabasesPath(), fileName);
    final db = await driver.openDatabase(
      location,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: false,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          // sqflite treats user_version 0 as new, even for an existing schema.
          // Android can create its own metadata table before this callback.
          final existing = await db.rawQuery('''
            SELECT 1 FROM sqlite_master
            WHERE name NOT GLOB 'sqlite_*' AND name <> 'android_metadata'
            LIMIT 1
          ''');
          if (existing.isNotEmpty) {
            throw UnsupportedError(
              'Cannot initialize a nonempty unversioned database',
            );
          }

          // sqflite already runs this callback in a transaction.
          await DatabaseSchema.createExpenses(db);
          await DatabaseSchema.createBudgets(db);
          await DatabaseSchema.createPlaceRules(db);
        },
        onUpgrade: _unsupportedVersion,
        onDowngrade: _unsupportedVersion,
      ),
    );
    return OvoloDatabase._(db);
  }

  static Future<void> _unsupportedVersion(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    throw UnsupportedError(
      'Unsupported database version change: $oldVersion to $newVersion',
    );
  }

  Future<void> close() => database.close();
}
