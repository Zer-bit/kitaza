import 'package:sqflite/sqflite.dart';

import '../../../core/formatting/centavos.dart';
import '../../analysis/typed_sale_cost.dart';
import '../../models/sale.dart';
import '../../models/sale_day.dart';
import '../../models/sale_line.dart';

class SaleDao {
  const SaleDao(this._db);

  final DatabaseExecutor _db;

  /// Writes the sale, its lines and the stock deduction together. Called
  /// inside a transaction by the repository.
  Future<void> insert(String storeId, Sale sale) async {
    await _db.insert('sales', {
      ...sale.toRow(),
      'store_id': storeId,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await _db.delete('sale_items', where: 'sale_id = ?', whereArgs: [sale.id]);

    final batch = _db.batch();
    for (final line in sale.lines) {
      batch.insert('sale_items', line.toRow());

      if (line.productId != null) {
        batch.rawUpdate(
          'UPDATE products SET stock_quantity = stock_quantity - ?, updated_at = ? WHERE id = ?',
          [
            line.quantity,
            DateTime.now().toUtc().toIso8601String(),
            line.productId,
          ],
        );
      }
    }
    await batch.commit(noResult: true);
  }

  /// Newest first, each with its puhunan counted as the home screen counts
  /// it, so the profit beside a sale agrees with "You earned".
  Future<List<Sale>> recent(
    String storeId, {
    required int typedSaleCostPercent,
    DateTime? from,
    DateTime? to,
    int limit = 50,
    int offset = 0,
  }) async {
    final where = StringBuffer('s.store_id = ? AND s.deleted_at IS NULL');
    final args = <Object?>[typedSaleCostPercent, storeId];

    if (from != null) {
      where.write(' AND s.occurred_at >= ?');
      args.add(from.toUtc().toIso8601String());
    }
    if (to != null) {
      where.write(' AND s.occurred_at < ?');
      args.add(to.toUtc().toIso8601String());
    }

    final rows = await _db.rawQuery(
      '''
      SELECT s.*, ${TypedSaleCost.saleCostSql} AS counted_cost
      FROM sales s
      ${TypedSaleCost.costedLinesJoin}
      WHERE $where
      GROUP BY s.id
      ORDER BY s.occurred_at DESC
      LIMIT ? OFFSET ?
      ''',
      [...args, limit, offset],
    );

    return rows.map(Sale.fromRow).toList(growable: false);
  }

  /// One row per local day that had a sale, newest first.
  Future<List<SaleDay>> days(
    String storeId, {
    required int typedSaleCostPercent,
    required DateTime from,
    required DateTime to,
  }) async {
    final rows = await _db.rawQuery(
      '''
      SELECT day,
             COUNT(*)                           AS sale_count,
             COALESCE(SUM(total_amount), 0)     AS sales_total,
             COALESCE(SUM(total_amount - cost), 0) AS profit
      FROM (
        SELECT s.id, s.total_amount,
               date(s.occurred_at, 'localtime') AS day,
               ${TypedSaleCost.saleCostSql} AS cost
        FROM sales s
        ${TypedSaleCost.costedLinesJoin}
        WHERE s.store_id = ? AND s.deleted_at IS NULL
          AND s.occurred_at >= ? AND s.occurred_at < ?
        GROUP BY s.id
      )
      GROUP BY day
      ORDER BY day DESC
      ''',
      [
        typedSaleCostPercent,
        storeId,
        from.toUtc().toIso8601String(),
        to.toUtc().toIso8601String(),
      ],
    );

    return [
      for (final row in rows)
        SaleDay(
          day: DateTime.parse(row['day']! as String),
          saleCount: row['sale_count']! as int,
          salesTotal: Centavos.toPesos((row['sales_total']! as num).round()),
          profit: Centavos.toPesos((row['profit']! as num).round()),
        ),
    ];
  }

  Future<List<SaleLine>> linesFor(String saleId) async {
    final rows = await _db.query(
      'sale_items',
      where: 'sale_id = ?',
      whereArgs: [saleId],
    );
    return rows.map(SaleLine.fromRow).toList(growable: false);
  }

  /// Attaches lines to a page of sales with one extra query instead of one
  /// per row, which keeps the history list smooth while scrolling.
  Future<Map<String, List<SaleLine>>> linesForAll(List<String> saleIds) async {
    if (saleIds.isEmpty) return const {};

    final placeholders = List.filled(saleIds.length, '?').join(', ');
    final rows = await _db.rawQuery(
      'SELECT * FROM sale_items WHERE sale_id IN ($placeholders)',
      saleIds,
    );

    final grouped = <String, List<SaleLine>>{};
    for (final row in rows) {
      final line = SaleLine.fromRow(row);
      grouped.putIfAbsent(line.saleId, () => []).add(line);
    }
    return grouped;
  }

  /// Voiding restores stock so a mistyped sale does not leave the count wrong.
  Future<void> voidSale(String saleId) async {
    final lines = await linesFor(saleId);
    final now = DateTime.now().toUtc().toIso8601String();

    final batch = _db.batch();
    batch.update(
      'sales',
      {'deleted_at': now, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [saleId],
    );

    for (final line in lines) {
      if (line.productId == null) continue;
      batch.rawUpdate(
        'UPDATE products SET stock_quantity = stock_quantity + ?, updated_at = ? WHERE id = ?',
        [line.quantity, now, line.productId],
      );
    }

    await batch.commit(noResult: true);
  }
}
