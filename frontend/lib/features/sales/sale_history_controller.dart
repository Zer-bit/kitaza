import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/keep_for.dart';
import '../../data/models/sale.dart';
import '../../data/models/sale_day.dart';
import '../../data/repositories/data_revision.dart';
import '../../data/repositories/sale_repository.dart';
import '../dashboard/dashboard_controller.dart';

/// Today's sales, listed one by one.
final saleHistoryProvider = FutureProvider.autoDispose<List<Sale>>((ref) {
  ref.keepFor(tabDataLifetime);
  ref.watch(dataRevisionProvider);
  final period = ref.watch(selectedPeriodProvider);
  final now = DateTime.now();

  return ref
      .watch(saleRepositoryProvider)
      .history(from: period.startOf(now), to: now, limit: 200);
});

/// This week's or this month's sales, one card per day.
final saleDaysProvider = FutureProvider.autoDispose<List<SaleDay>>((ref) {
  ref.keepFor(tabDataLifetime);
  ref.watch(dataRevisionProvider);
  final period = ref.watch(selectedPeriodProvider);
  final now = DateTime.now();

  return ref
      .watch(saleRepositoryProvider)
      .days(from: period.startOf(now), to: now);
});

/// Every sale on one local day, for that day's page.
final saleDayProvider = FutureProvider.autoDispose.family<List<Sale>, DateTime>(
  (ref, day) {
    ref.watch(dataRevisionProvider);
    return ref.watch(saleRepositoryProvider).onDay(day);
  },
);
