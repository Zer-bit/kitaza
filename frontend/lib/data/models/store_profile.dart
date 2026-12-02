class StoreProfile {
  const StoreProfile({
    required this.id,
    required this.name,
    this.businessType = 'sari_sari',
    this.currencyCode = 'PHP',
    this.shareBenchmarks = true,
    this.typedSaleCostPercent,
  });

  final String id;
  final String name;
  final String businessType;
  final String currencyCode;

  /// Whether this store's totals join the anonymous comparisons other
  /// owners see. Always true offline, where nothing leaves the phone.
  final bool shareBenchmarks;

  /// Of every ₱100 typed on the keypad, about how much the owner says was
  /// puhunan. Null until they answer; the figures use a suggestion then.
  final int? typedSaleCostPercent;

  StoreProfile copyWith({int? typedSaleCostPercent}) => StoreProfile(
    id: id,
    name: name,
    businessType: businessType,
    currencyCode: currencyCode,
    shareBenchmarks: shareBenchmarks,
    typedSaleCostPercent: typedSaleCostPercent ?? this.typedSaleCostPercent,
  );

  factory StoreProfile.fromJson(Map<String, dynamic> json) => StoreProfile(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'My store',
    businessType: json['business_type'] as String? ?? 'sari_sari',
    currencyCode: json['currency_code'] as String? ?? 'PHP',
    shareBenchmarks: json['share_benchmarks'] as bool? ?? true,
    typedSaleCostPercent: (json['typed_sale_cost_percent'] as num?)?.toInt(),
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'name': name,
    'business_type': businessType,
    'currency_code': currencyCode,
    'share_benchmarks': shareBenchmarks ? 1 : 0,
    'typed_sale_cost_percent': typedSaleCostPercent,
  };

  factory StoreProfile.fromRow(Map<String, Object?> row) => StoreProfile(
    id: row['id'] as String,
    name: row['name'] as String,
    businessType: row['business_type'] as String? ?? 'sari_sari',
    currencyCode: row['currency_code'] as String? ?? 'PHP',
    shareBenchmarks: ((row['share_benchmarks'] as num?)?.toInt() ?? 1) == 1,
    typedSaleCostPercent: (row['typed_sale_cost_percent'] as num?)?.toInt(),
  );
}
