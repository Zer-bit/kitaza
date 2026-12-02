import 'package:sqflite/sqflite.dart';

import '../../../core/formatting/centavos.dart';
import '../../analysis/typed_sale_cost.dart';

/// Reads what [TypedSaleCost] needs from the phone's own copy of the store.
class CostingDao {
  const CostingDao(this._db);

  final DatabaseExecutor _db;

  /// The owner's answer, or a suggestion from the store's products until
  /// there is one. Mirrors the server's `typed_sale_cost_percent`.
  Future<({int percent, bool answered})> typedSaleCostPercent(
    String storeId,
  ) async {
    final stores = await _db.query(
      'stores',
      columns: ['typed_sale_cost_percent'],
      where: 'id = ?',
      whereArgs: [storeId],
      limit: 1,
    );
    final answered = stores.isEmpty
        ? null
        : (stores.first['typed_sale_cost_percent'] as num?)?.toInt();
    if (answered != null) return (percent: answered, answered: true);

    final products = await _db.query(
      'products',
      columns: ['cost_price', 'selling_price'],
      where: 'store_id = ? AND deleted_at IS NULL AND cost_price > 0 AND selling_price > 0',
      whereArgs: [storeId],
    );
    return (
      percent: TypedSaleCost.suggest([
        for (final row in products)
          (
            cost: Centavos.toPesos(row['cost_price'] as int? ?? 0),
            price: Centavos.toPesos(row['selling_price'] as int? ?? 0),
          ),
      ]),
      answered: false,
    );
  }
}
