import 'expense_category.dart';
import 'owner_withdrawal.dart';

class DailyProfitPoint {
  const DailyProfitPoint({
    required this.day,
    required this.salesTotal,
    required this.expensesTotal,
    required this.netProfit,
  });

  final DateTime day;
  final double salesTotal;
  final double expensesTotal;
  final double netProfit;
}

class ProductPerformance {
  const ProductPerformance({
    required this.productName,
    required this.quantitySold,
    required this.revenue,
    required this.profit,
  });

  final String productName;
  final double quantitySold;
  final double revenue;
  final double profit;
}

class ExpenseSlice {
  const ExpenseSlice({
    required this.category,
    required this.totalAmount,
    required this.entryCount,
  });

  final ExpenseCategory category;
  final double totalAmount;
  final int entryCount;
}

/// An expense well outside the store's own normal range for its category.
class UnusualExpense {
  const UnusualExpense({
    required this.category,
    this.description,
    required this.amount,
    required this.categoryAverage,
    required this.timesAboveAverage,
    required this.occurredAt,
  });

  final ExpenseCategory category;
  final String? description;
  final double amount;
  final double categoryAverage;
  final double timesAboveAverage;
  final DateTime occurredAt;
}

class PeriodReport {
  const PeriodReport({
    required this.trend,
    required this.topProducts,
    required this.expenseBreakdown,
    required this.unusualExpenses,
    this.withdrawals = const [],
  });

  final List<DailyProfitPoint> trend;
  final List<ProductPerformance> topProducts;
  final List<ExpenseSlice> expenseBreakdown;
  final List<UnusualExpense> unusualExpenses;

  /// Money the owner took out in the period, newest first.
  final List<OwnerWithdrawal> withdrawals;

  static const PeriodReport empty = PeriodReport(
    trend: [],
    topProducts: [],
    expenseBreakdown: [],
    unusualExpenses: [],
  );
}
