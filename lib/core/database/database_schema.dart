import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

final class DatabaseSchema {
  DatabaseSchema._();

  // SQLite trim() only removes spaces by default. Include Dart trim whitespace.
  static const _whitespace = '''
    char(9,10,11,12,13,32,133,160,5760,8192,8193,8194,8195,8196,8197,
         8198,8199,8200,8201,8202,8232,8233,8239,8287,12288,65279)
  ''';

  /// Creates only the expenses table and indexes in the caller's database or transaction.
  static Future<void> createExpenses(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE expenses (
        id TEXT NOT NULL PRIMARY KEY CHECK (typeof(id) = 'text' AND length(trim(id, $_whitespace)) > 0),
        amount_cents INTEGER NOT NULL
          CHECK (typeof(amount_cents) = 'integer' AND amount_cents > 0),
        merchant TEXT NOT NULL CHECK (typeof(merchant) = 'text' AND length(trim(merchant, $_whitespace)) > 0),
        category_id TEXT NOT NULL CHECK (typeof(category_id) = 'text' AND length(trim(category_id, $_whitespace)) > 0),
        expense_date TEXT NOT NULL CHECK (
          typeof(expense_date) = 'text'
          AND expense_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
          AND date(expense_date, '+0 days') IS expense_date
        ),
        entry_method TEXT NOT NULL CHECK (
          typeof(entry_method) = 'text' AND entry_method IN ('manual', 'camera', 'voice')
        ),
        latitude REAL,
        longitude REAL,
        created_at_us INTEGER NOT NULL CHECK (typeof(created_at_us) = 'integer'),
        updated_at_us INTEGER NOT NULL CHECK (typeof(updated_at_us) = 'integer'),
        CHECK (updated_at_us >= created_at_us),
        CHECK (
          (latitude IS NULL AND longitude IS NULL)
          OR (
            latitude IS NOT NULL AND longitude IS NOT NULL
            AND latitude BETWEEN -90 AND 90
            AND longitude BETWEEN -180 AND 180
          )
        )
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_expenses_date ON expenses(expense_date)',
    );
    await db.execute('''
      CREATE INDEX idx_expenses_category_date ON expenses(category_id, expense_date)
    ''');
  }

  /// Creates the budgets table and enforces uniqueness per monthly scope.
  static Future<void> createBudgets(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE budgets (
        id TEXT NOT NULL PRIMARY KEY CHECK (typeof(id) = 'text' AND length(trim(id, $_whitespace)) > 0),
        year INTEGER NOT NULL CHECK (typeof(year) = 'integer' AND year >= 1),
        month INTEGER NOT NULL CHECK (typeof(month) = 'integer' AND month BETWEEN 1 AND 12),
        category_id TEXT CHECK (
          category_id IS NULL OR (
            typeof(category_id) = 'text' AND length(category_id) > 0
            AND category_id = trim(category_id, $_whitespace)
          )
        ),
        monthly_limit_cents INTEGER NOT NULL
          CHECK (typeof(monthly_limit_cents) = 'integer' AND monthly_limit_cents >= 0)
      )
    ''');
    // A single unique index on (year, month, category_id) would allow duplicate NULL scopes.
    await db.execute('''
      CREATE UNIQUE INDEX ux_budgets_total_month
      ON budgets(year, month)
      WHERE category_id IS NULL
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX ux_budgets_category_month
      ON budgets(year, month, category_id)
      WHERE category_id IS NOT NULL
    ''');
  }

  /// Creates the place rules table without seeding or registering any places.
  static Future<void> createPlaceRules(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE place_rules (
        id TEXT NOT NULL PRIMARY KEY
          CHECK (typeof(id) = 'text' AND length(trim(id, $_whitespace)) > 0),
        place_label TEXT NOT NULL
          CHECK (typeof(place_label) = 'text' AND length(trim(place_label, $_whitespace)) > 0),
        latitude REAL NOT NULL
          CHECK (typeof(latitude) = 'real' AND latitude BETWEEN -90 AND 90),
        longitude REAL NOT NULL
          CHECK (typeof(longitude) = 'real' AND longitude BETWEEN -180 AND 180),
        radius_meters REAL NOT NULL CHECK (
          typeof(radius_meters) = 'real' AND radius_meters > 0
          AND radius_meters <= ${double.maxFinite}
        ),
        category_id TEXT CHECK (
          category_id IS NULL OR (
            typeof(category_id) = 'text' AND length(category_id) > 0
            AND category_id = trim(category_id, $_whitespace)
          )
        ),
        is_enabled INTEGER NOT NULL
          CHECK (typeof(is_enabled) = 'integer' AND is_enabled IN (0, 1))
      )
    ''');
  }
}
