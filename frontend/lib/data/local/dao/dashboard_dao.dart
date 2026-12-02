import 'package:sqflite/sqflite.dart';

import '../../../core/formatting/centavos.dart';
import '../../analysis/typed_sale_cost.dart';
import '../../models/dashboard_summary.dart';

class SalesTotals {
  const SalesTotals({
    required this.salesTotal,
    required this.costTotal,
    required this.saleCount,
  });

  final double salesTotal;
  final double costTotal;
  final int saleCount;

  static const SalesTotals zero = SalesTotals(
    salesTotal: 0,
    costTotal: 0,
    saleCount: 0,
  );
}

/// Computes the dashboard numbers straight from SQLite. This is what makes the
/// home screen work with the phone in airplane mode, and it uses the same
/// formulas as the server so the two never disagree.
class DashboardDao {
  const DashboardDao(this._db);

  final DatabaseExecutor _db;

  /// Totals for the window, with every line costed as [TypedSaleCost]
  /// describes, keypad sales at [typedSaleCostPercent].
  Future<SalesTotals> salesTotals(
    String storeId,
    DateTime from,
    DateTime to, {
    required int typedSaleCostPercent,
  }) async {
    final rows = await _db.rawQuery(
      '''
      SELECT COALESCE(SUM(total_amount), 0) AS sales_total,
             COALESCE(SUM(cost), 0)         AS cost_total,
             COUNT(*)                       AS sale_count
      FROM (
        SELECT s.id, s.total_amount, ${TypedSaleCost.saleCostSql} AS cost
        FROM sales s
        ${TypedSaleCost.costedLinesJoin}
        WHERE s.store_id = ? AND s.deleted_at IS NULL
          AND s.occurred_at >= ? AND s.occurred_at < ?
        GROUP BY s.id
      )
      ''',
      [
        typedSaleCostPercent,
        storeId,
        from.toUtc().toIso8601String(),
        to.toUtc().toIso8601String(),
      ],
    );

    final row = rows.first;
    return SalesTotals(
      salesTotal: Centavos.toPesos((row['sales_total'] as num?)?.toInt() ?? 0),
      costTotal: Centavos.toPesos((row['cost_total'] as num?)?.round() ?? 0),
      saleCount: (row['sale_count'] as int?) ?? 0,
    );
  }

  /// What makes the cost of goods less than exact: keypad sales, costed at
  /// an estimate, and products sold with no cost price at all.
  Future<({double typedSalesTotal, List<String> uncostedProductIds})> costGaps(
    String storeId,
    DateTime from,
    DateTime to,
  ) async {
    final args = [
      storeId,
      from.toUtc().toIso8601String(),
      to.toUtc().toIso8601String(),
    ];
    final typed = await _db.rawQuery('''
      SELECT COALESCE(SUM(i.line_total), 0) AS typed_total
      FROM sales s
      JOIN sale_items i ON i.sale_id = s.id
      WHERE s.store_id = ? AND s.deleted_at IS NULL
        AND s.occurred_at >= ? AND s.occurred_at < ?
        AND i.product_id IS NULL
      ''', args);

    // Products still without a cost price, so their sales count as all
    // profit. A deleted product cannot be given one, so it is not asked for.
    final uncosted = await _db.rawQuery('''
      SELECT DISTINCT p.id AS id, p.name AS name
      FROM sales s
      JOIN sale_items i ON i.sale_id = s.id
      JOIN products p ON p.id = i.product_id
      WHERE s.store_id = ? AND s.deleted_at IS NULL
        AND s.occurred_at >= ? AND s.occurred_at < ?
        AND i.unit_cost = 0 AND p.cost_price = 0 AND p.deleted_at IS NULL
      ORDER BY p.name
      ''', args);

    return (
      typedSalesTotal: Centavos.toPesos(
        (typed.first['typed_total'] as num?)?.round() ?? 0,
      ),
      uncostedProductIds: [for (final row in uncosted) row['id']! as String],
    );
  }

  /// Running costs only: stock bought is counted as it sells, in the cost of
  /// goods, never again here.
  Future<double> expensesTotal(String storeId, DateTime from, DateTime to) =>
      _sumAmount(
        'expenses',
        storeId,
        from,
        to,
        excludeCategory: TypedSaleCost.stockCategory,
      );

  Future<double> withdrawalsTotal(String storeId, DateTime from, DateTime to) =>
      _sumAmount('owner_withdrawals', storeId, from, to);

  Future<BestSeller?> bestSeller(
    String storeId,
    DateTime from,
    DateTime to,
  ) async {
    final rows = await _db.rawQuery(
      '''
      SELECT i.product_name        AS product_name,
             SUM(i.quantity)       AS quantity_sold,
             SUM(i.line_total)     AS revenue
      FROM sale_items i
      JOIN sales s ON s.id = i.sale_id
      WHERE s.store_id = ? AND s.deleted_at IS NULL
        AND s.occurred_at >= ? AND s.occurred_at < ?
      GROUP BY i.product_name
      ORDER BY revenue DESC
      LIMIT 1
      ''',
      [storeId, from.toUtc().toIso8601String(), to.toUtc().toIso8601String()],
    );

    if (rows.isEmpty) return null;

    final row = rows.first;
    return BestSeller(
      productName: row['product_name'] as String,
      quantitySold: readDouble(row['quantity_sold']),
      revenue: Centavos.toPesos((row['revenue'] as num?)?.toInt() ?? 0),
    );
  }

  /// The table name comes from this class only, never from user input.
  Future<double> _sumAmount(
    String table,
    String storeId,
    DateTime from,
    DateTime to, {
    String? excludeCategory,
  }) async {
    final rows = await _db.rawQuery(
      '''
      SELECT COALESCE(SUM(amount), 0) AS total FROM $table
      WHERE store_id = ? AND deleted_at IS NULL
        AND occurred_at >= ? AND occurred_at < ?
        ${excludeCategory == null ? '' : 'AND category <> ?'}
      ''',
      [
        storeId,
        from.toUtc().toIso8601String(),
        to.toUtc().toIso8601String(),
        ?excludeCategory,
      ],
    );

    return Centavos.toPesos((rows.first['total'] as num?)?.toInt() ?? 0);
  }
}
