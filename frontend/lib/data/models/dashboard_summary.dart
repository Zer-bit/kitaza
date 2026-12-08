import 'business_health.dart';
import 'report_period.dart';

class BestSeller {
  const BestSeller({
    required this.productName,
    required this.quantitySold,
    required this.revenue,
  });

  final String productName;
  final double quantitySold;
  final double revenue;
}

/// Everything the home screen shows, computed either locally from SQLite or
/// fetched from the API. Both paths produce this same shape.
class DashboardSummary {
  const DashboardSummary({
    required this.period,
    required this.salesTotal,
    required this.saleCount,
    required this.costOfGoods,
    required this.expensesTotal,
    required this.withdrawalsTotal,
    required this.previousNetProfit,
    required this.lowStockCount,
    required this.health,
    this.bestSeller,
    this.typedSalesTotal = 0,
    this.typedSaleCostPercent = 80,
    this.typedShareAnswered = true,
    this.uncostedProductIds = const [],
  });

  final ReportPeriod period;
  final double salesTotal;
  final int saleCount;
  final double costOfGoods;
  final double expensesTotal;
  final double withdrawalsTotal;
  final double previousNetProfit;
  final int lowStockCount;
  final BusinessHealth health;
  final BestSeller? bestSeller;

  /// Keypad sales (typed amounts, no product) in the period. Their puhunan
  /// is [typedSaleCostPercent] of this, an estimate, so the explanation says
  /// "about" whenever it is above zero.
  final double typedSalesTotal;

  /// Of every ₱100 typed on the keypad, the pesos counted as puhunan.
  final int typedSaleCostPercent;

  /// False while [typedSaleCostPercent] is Kitaza's suggestion and the owner
  /// has not yet said whether it is about right.
  final bool typedShareAnswered;

  /// Products sold in the period with no cost price, so counted as all
  /// profit until the owner adds one.
  final List<String> uncostedProductIds;

  /// Sales − puhunan of the items sold − running expenses. Stock bought is
  /// not an expense here: it is counted as it sells, in [costOfGoods].
  double get netProfit => salesTotal - costOfGoods - expensesTotal;

  bool get costOfGoodsIsEstimate => typedSalesTotal > 0;

  /// What the business kept of what it earned once the owner's withdrawals
  /// are taken out. Below zero, the owner took out more than was earned.
  /// The server sends the same figure as `cash_movement`.
  double get leftInBusiness => netProfit - withdrawalsTotal;

  bool get hasActivity => saleCount > 0 || expensesTotal > 0;

  static DashboardSummary empty(ReportPeriod period) => DashboardSummary(
    period: period,
    salesTotal: 0,
    saleCount: 0,
    costOfGoods: 0,
    expensesTotal: 0,
    withdrawalsTotal: 0,
    previousNetProfit: 0,
    lowStockCount: 0,
    health: BusinessHealth.unknown,
  );
}
