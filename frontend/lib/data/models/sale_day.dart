/// One day of sales, for the cards on the Sales screen. Profit is worked
/// out the same way as the home screen's figures (see `TypedSaleCost`), so a
/// week of day cards adds up to what the dashboard shows before expenses.
class SaleDay {
  const SaleDay({
    required this.day,
    required this.saleCount,
    required this.salesTotal,
    required this.profit,
  });

  /// Midnight, local time, of the day.
  final DateTime day;
  final int saleCount;
  final double salesTotal;
  final double profit;
}
