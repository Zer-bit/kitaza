/// What a period's goods cost, the one figure profit depends on.
///
/// Every sale line is costed once:
/// - a product line at the cost it was sold at, or the product's current
///   cost price when it was sold before one was set (the line then says 0);
/// - a keypad line, which has no product, at the store's typed-sale share of
///   its amount: the owner's answer to "of every ₱100 you type, about how
///   much was puhunan?", or [suggest] until they answer.
///
/// Stock bought is never an expense in profit: it is counted here, as each
/// item sells. Counting it in both places was Phase 11's double count.
///
/// Mirrors the server's `features/costing.rs`. The two must agree, or the
/// dashboard would change its figure when the phone syncs.
abstract final class TypedSaleCost {
  /// Used when no product has a cost price to suggest a better share: a
  /// typical sari-sari markup of about 25%.
  static const int defaultPercent = 80;

  /// The expense category for stock bought. Older records keep it, and older
  /// phones may still send it, but it is never counted in profit.
  static const String stockCategory = 'inventory';

  /// The cost of one sale line in integer centavos, as SQL. `i` is
  /// `sale_items`, `p` its product (left-joined, may be null), and the one
  /// `?` the typed-sale share.
  static const String lineCostSql = '''
    CASE
      WHEN i.product_id IS NULL THEN i.line_total * ? / 100.0
      WHEN i.unit_cost = 0 THEN COALESCE(p.cost_price, 0) * i.quantity
      ELSE i.unit_cost * i.quantity
    END''';

  /// The cost of one whole sale, for a query grouped by sale. A sale with no
  /// lines keeps the cost stored on it, so nothing counts as free for want
  /// of lines.
  static const String saleCostSql =
      'CASE WHEN COUNT(i.id) = 0 THEN s.cost_amount ELSE SUM($lineCostSql) END';

  static const String costedLinesJoin = '''
    LEFT JOIN sale_items i ON i.sale_id = s.id
    LEFT JOIN products p ON p.id = i.product_id''';

  /// The middle cost-to-price share of the store's own products, to the
  /// nearest 5, kept between 5 and 95. With no costed product, the default.
  static int suggest(Iterable<({double cost, double price})> products) {
    final shares = [
      for (final product in products)
        if (product.cost > 0 && product.price > 0)
          product.cost / product.price * 100,
    ]..sort();
    if (shares.isEmpty) return defaultPercent;

    final middle = shares.length ~/ 2;
    final median = shares.length.isEven
        ? (shares[middle - 1] + shares[middle]) / 2
        : shares[middle];

    return ((median / 5).round() * 5).clamp(5, 95);
  }
}
