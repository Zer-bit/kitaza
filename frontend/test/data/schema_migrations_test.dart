import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitaza_app/core/config/app_config.dart';
import 'package:kitaza_app/data/local/database/local_database.dart';
import 'package:kitaza_app/data/local/database/schema_migrations.dart';
import 'package:kitaza_app/data/local/database/schema_statements.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A phone still on the first released schema, with a sale on it.
Future<String> _versionOnePhone(Directory folder) async {
  final path = p.join(folder.path, 'kitaza.db');
  final db = await databaseFactoryFfi.openDatabase(path);
  for (final statement in [
    ...SchemaStatements.createTables,
    ...SchemaStatements.createIndexes,
  ]) {
    await db.execute(statement);
  }
  await db.insert('stores', {'id': 's', 'name': 'Old Store'});
  await db.insert('sales', {
    'id': 'sale-1',
    'store_id': 's',
    'total_amount': 4200,
    'occurred_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  });
  // Waiting to upload when the phone is updated.
  await db.insert('sync_queue', {
    'entity': 'sales',
    'entity_id': 'sale-1',
    'payload': '{"id":"sale-1"}',
    'created_at': '2026-01-01T00:00:00Z',
  });
  // Three items as an older phone holds them: one sold out after being
  // stocked, one never counted, one on the shelf.
  for (final (id, stock) in [('sold-out', 0), ('never', 0), ('shelf', 4)]) {
    await db.insert('products', {
      'id': id,
      'store_id': 's',
      'name': id,
      'stock_quantity': stock,
      'updated_at': '2026-01-01T00:00:00Z',
    });
  }
  await db.insert('stock_movements', {
    'id': 'delivery',
    'store_id': 's',
    'product_id': 'sold-out',
    'movement': 'stock_in',
    'quantity': 6,
    'occurred_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  });
  await db.execute('PRAGMA user_version = 1');
  await db.close();
  return path;
}

Future<Database> _openAsTheAppWould(String path) =>
    databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppConfig.databaseVersion,
        singleInstance: false,
        onUpgrade: (db, from, to) => SchemaMigrations.migrate(db, from, to),
      ),
    );

Future<List<String>> _schemaOf(Database db) async {
  final rows = await db.rawQuery(
    "SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  return rows
      .map(
        (row) => (row['sql'] as String).replaceAll(RegExp(r'\s+'), ' ').trim(),
      )
      .toList();
}

void main() {
  late Directory folder;

  setUp(() async {
    sqfliteFfiInit();
    folder = await Directory.systemTemp.createTemp('kitaza-migrate');
  });
  tearDown(() => folder.delete(recursive: true));

  test('the app opens the newest schema version there is', () {
    expect(AppConfig.databaseVersion, SchemaMigrations.latestVersion);
  });

  test('an existing phone upgrades without losing a single sale', () async {
    final db = await _openAsTheAppWould(await _versionOnePhone(folder));
    addTearDown(db.close);

    final sales = await db.query('sales');
    expect(sales.single['total_amount'], 4200);
    expect(
      (await db.rawQuery('PRAGMA user_version')).first.values.first,
      AppConfig.databaseVersion,
    );
    expect(
      await db.query('error_reports'),
      isEmpty,
      reason: 'the new table exists',
    );
  });

  test('items start counted only if they were ever stocked', () async {
    // Phase 11.4, the same rule as the server's migration: nothing sold
    // today is suddenly blocked at the counter.
    final db = await _openAsTheAppWould(await _versionOnePhone(folder));
    addTearDown(db.close);

    final rows = await db.query('products', orderBy: 'id');
    expect(
      {for (final row in rows) row['id']: row['track_stock']},
      {'never': 0, 'shelf': 1, 'sold-out': 1},
    );
  });

  test(
    'unsent changes survive the upgrade and stay with their store',
    () async {
      final db = await _openAsTheAppWould(await _versionOnePhone(folder));
      addTearDown(db.close);

      final queued = await db.query('sync_queue');
      expect(queued.single['entity_id'], 'sale-1');
      expect(queued.single['store_id'], 's');
    },
  );

  test(
    'a new install and an upgraded phone end up with the same schema',
    () async {
      final upgraded = await _openAsTheAppWould(await _versionOnePhone(folder));
      addTearDown(upgraded.close);

      final fresh = await databaseFactoryFfi.openDatabase(
        p.join(folder.path, 'fresh.db'),
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(fresh.close);
      await LocalDatabase.applySchema(fresh);

      expect(await _schemaOf(fresh), await _schemaOf(upgraded));
    },
  );
}
