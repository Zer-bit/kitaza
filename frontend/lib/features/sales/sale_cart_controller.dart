import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/payment_method.dart';
import '../../data/models/product.dart';
import '../../data/repositories/sale_repository.dart';

/// The in-progress sale. Lives only as long as the record-sale screen.
class SaleCart extends Notifier<List<CartLine>> {
  @override
  List<CartLine> build() => const [];

  double get total => state.fold(0, (sum, line) => sum + line.total);

  /// Tapping the same product again bumps its quantity instead of adding a
  /// second row, which is what a cashier expects.
  ///
  /// A counted item is not added past what is on the shelf: the call then
  /// returns how many there are, for the "Add stock first?" question. Null
  /// means it was added.
  double? addProduct(Product product) {
    final existing = state.indexWhere((line) => line.productId == product.id);
    final inCart = existing >= 0 ? state[existing].quantity : 0.0;
    final limit = product.sellableQuantity;
    if (limit != null && inCart + 1 > limit) return limit;

    if (existing >= 0) {
      final updated = [...state];
      updated[existing] = updated[existing].copyWith(
        quantity: inCart + 1,
        stockLimit: limit,
      );
      state = updated;
      return null;
    }

    state = [...state, CartLine.fromProduct(product)];
    return null;
  }

  /// After stock was added mid-sale, so the line may now go higher.
  void refreshStock(Product product) {
    state = [
      for (final line in state)
        if (line.productId == product.id)
          CartLine(
            key: line.key,
            productId: line.productId,
            productName: line.productName,
            quantity: line.quantity,
            unitPrice: line.unitPrice,
            unitCost: line.unitCost,
            stockLimit: product.sellableQuantity,
          )
        else
          line,
    ];
  }

  /// How many of [productId] the cart holds, for the line under the camera.
  double quantityOf(String productId) => state
      .where((line) => line.productId == productId)
      .fold(0, (sum, line) => sum + line.quantity);

  void addQuickAmount(double amount) {
    if (amount <= 0) return;
    state = [...state, CartLine.quick(amount)];
  }

  /// Like [addProduct], refuses to raise a counted item past the shelf and
  /// returns how many there are. Lowering is always allowed.
  double? changeQuantity(String key, double quantity) {
    if (quantity <= 0) {
      remove(key);
      return null;
    }

    final line = state.where((line) => line.key == key).firstOrNull;
    final limit = line?.stockLimit;
    if (line != null &&
        limit != null &&
        quantity > line.quantity &&
        quantity > limit) {
      return limit;
    }

    state = [
      for (final line in state)
        if (line.key == key) line.copyWith(quantity: quantity) else line,
    ];
    return null;
  }

  void remove(String key) =>
      state = state.where((line) => line.key != key).toList(growable: false);

  void clear() => state = const [];
}

final saleCartProvider = NotifierProvider.autoDispose<SaleCart, List<CartLine>>(
  SaleCart.new,
);

final selectedPaymentMethodProvider =
    NotifierProvider.autoDispose<SelectedPaymentMethod, PaymentMethod>(
      SelectedPaymentMethod.new,
    );

class SelectedPaymentMethod extends Notifier<PaymentMethod> {
  @override
  PaymentMethod build() => PaymentMethod.cash;

  void select(PaymentMethod method) => state = method;
}
