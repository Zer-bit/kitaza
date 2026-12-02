import '../../core/formatting/centavos.dart';

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.costPrice,
    required this.sellingPrice,
    required this.stockQuantity,
    required this.reorderLevel,
    required this.updatedAt,
    this.barcode,
    this.unitLabel = 'pc',
    this.isActive = true,
    this.trackStock = true,
  });

  final String id;
  final String name;
  final String? barcode;
  final String unitLabel;
  final double costPrice;
  final double sellingPrice;
  final double stockQuantity;
  final double reorderLevel;
  final bool isActive;

  /// Whether the shop counts this item. Off: never blocked at the counter
  /// and never "low", for things like ice or load that nobody counts.
  final bool trackStock;
  final DateTime updatedAt;

  double get marginPerUnit => sellingPrice - costPrice;

  double get marginPercent =>
      sellingPrice <= 0 ? 0 : (marginPerUnit / sellingPrice) * 100;

  bool get isLowOnStock =>
      trackStock && reorderLevel > 0 && stockQuantity <= reorderLevel;

  bool get isOutOfStock => trackStock && stockQuantity <= 0;

  /// Sold past zero, which only happens when two phones sold the last one
  /// while offline. The count is wrong, not the sales.
  bool get needsRecount => trackStock && stockQuantity < 0;

  /// How many more a sale may take, or null when the item is not counted.
  double? get sellableQuantity =>
      trackStock ? (stockQuantity < 0 ? 0 : stockQuantity) : null;

  Product copyWith({double? stockQuantity}) => Product(
    id: id,
    name: name,
    barcode: barcode,
    unitLabel: unitLabel,
    costPrice: costPrice,
    sellingPrice: sellingPrice,
    stockQuantity: stockQuantity ?? this.stockQuantity,
    reorderLevel: reorderLevel,
    isActive: isActive,
    trackStock: trackStock,
    updatedAt: updatedAt,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'name': name,
    'barcode': barcode,
    'unit_label': unitLabel,
    'cost_price': Centavos.fromPesos(costPrice),
    'selling_price': Centavos.fromPesos(sellingPrice),
    'stock_quantity': stockQuantity,
    'reorder_level': reorderLevel,
    'is_active': isActive ? 1 : 0,
    'track_stock': trackStock ? 1 : 0,
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  factory Product.fromRow(Map<String, Object?> row) => Product(
    id: row['id'] as String,
    name: row['name'] as String,
    barcode: row['barcode'] as String?,
    unitLabel: row['unit_label'] as String? ?? 'pc',
    costPrice: Centavos.toPesos(row['cost_price'] as int? ?? 0),
    sellingPrice: Centavos.toPesos(row['selling_price'] as int? ?? 0),
    stockQuantity: readDouble(row['stock_quantity']),
    reorderLevel: readDouble(row['reorder_level']),
    isActive: (row['is_active'] as int? ?? 1) == 1,
    trackStock: (row['track_stock'] as int? ?? 1) == 1,
    updatedAt: readDate(row['updated_at']),
  );

  /// Shape the API expects when this product is pushed to the cloud.
  ///
  /// Stock is deliberately absent: it reaches the server only through the
  /// stock ledger. Sending the current count here would be applied on top of
  /// the sales that produced it, deducting them twice.
  Map<String, Object?> toPushJson() => {
    'id': id,
    'name': name,
    'barcode': barcode,
    'unit_label': unitLabel,
    'cost_price': costPrice,
    'selling_price': sellingPrice,
    'opening_stock': 0,
    'reorder_level': reorderLevel,
    'track_stock': trackStock,
  };

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: json['id'] as String,
    name: json['name'] as String,
    barcode: json['barcode'] as String?,
    unitLabel: json['unit_label'] as String? ?? 'pc',
    costPrice: readDouble(json['cost_price']),
    sellingPrice: readDouble(json['selling_price']),
    stockQuantity: readDouble(json['stock_quantity']),
    reorderLevel: readDouble(json['reorder_level']),
    isActive: json['is_active'] as bool? ?? true,
    trackStock: json['track_stock'] as bool? ?? true,
    updatedAt: readDate(json['updated_at']),
  );
}
