import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Every change to the local schema since version 1, in order.
///
/// A new install builds version 1 and then runs these same steps, exactly as
/// an upgrading phone does, so the two can never end up with different
/// schemas. A step is never edited once released: fixes go in a new step.
abstract final class SchemaMigrations {
  static const Map<int, List<String>> _steps = {
    2: [
      // Crash and error reports, kept until they reach the server or the
      // owner sends them to support. One row per distinct error; repeats
      // bump `occurrences` instead of adding rows.
      '''
      CREATE TABLE error_reports (
        id          TEXT PRIMARY KEY,
        fingerprint TEXT NOT NULL,
        error_type  TEXT NOT NULL,
        message     TEXT NOT NULL,
        stack       TEXT,
        occurrences INTEGER NOT NULL DEFAULT 1,
        first_seen  TEXT NOT NULL,
        last_seen   TEXT NOT NULL,
        app_version TEXT NOT NULL,
        platform    TEXT NOT NULL
      )
      ''',
      'CREATE UNIQUE INDEX error_reports_fingerprint_idx ON error_reports (fingerprint)',
    ],
    3: [
      // One phone can now hold several stores, so each queued change
      // remembers which store it belongs to. Before this, a phone only ever
      // had one store, which is where every existing row goes.
      "ALTER TABLE sync_queue ADD COLUMN store_id TEXT NOT NULL DEFAULT ''",
      "UPDATE sync_queue SET store_id = COALESCE((SELECT id FROM stores LIMIT 1), '')",
    ],
    4: [
      // Whether a store's totals join the anonymous comparisons. Stores
      // that existed before the question was asked start as sharing, the
      // same as the server's default, and Settings can turn it off.
      'ALTER TABLE stores ADD COLUMN share_benchmarks INTEGER NOT NULL DEFAULT 1',
    ],
    5: [
      // Of every ₱100 typed on the keypad, about how much was puhunan. Null
      // until the owner answers; a suggestion from their products is used
      // until then. Same column as the server's.
      'ALTER TABLE stores ADD COLUMN typed_sale_cost_percent INTEGER',
    ],
    6: [
      // Whether the shop counts this item's stock. Off is for what nobody
      // counts (ice, load): never blocked at the counter, never "low".
      // Existing items are on if they have stock or were ever stocked or
      // counted, the same rule as the server's migration, so nothing sold
      // today is suddenly blocked.
      'ALTER TABLE products ADD COLUMN track_stock INTEGER NOT NULL DEFAULT 1',
      '''
      UPDATE products SET track_stock = 0
      WHERE stock_quantity <= 0
        AND NOT EXISTS (
          SELECT 1 FROM stock_movements m
          WHERE m.product_id = products.id
            AND m.movement IN ('stock_in', 'adjustment')
            AND m.deleted_at IS NULL
        )
      ''',
    ],
  };

  static int get latestVersion => _steps.keys.fold(
    1,
    (latest, version) => version > latest ? version : latest,
  );

  static Future<void> migrate(DatabaseExecutor db, int from, int to) async {
    for (var version = from + 1; version <= to; version++) {
      for (final statement in _steps[version] ?? const <String>[]) {
        await db.execute(statement);
      }
    }
  }
}
