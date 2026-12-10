import '../config/api_config.dart';

int _asInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

int? _asIntOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  final text = value.toString().trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return null;
  return int.tryParse(text);
}

String _asString(dynamic value) => value?.toString().trim() ?? '';

String? _asStringOrNull(dynamic value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty || text.toLowerCase() == 'null') return null;
  return text;
}

List<String> _asStringList(dynamic value) {
  if (value is List) {
    return value
        .map((e) => e?.toString().trim() ?? '')
        .where((e) => e.isNotEmpty)
        .toList();
  }
  if (value is String && value.trim().isNotEmpty) {
    return value
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  return const [];
}

class PromoModel {
  const PromoModel({
    required this.id,
    required this.name,
    this.slug,
    this.description,
    this.bannerUrl,
    required this.type,
    this.typeLabel,
    this.value = 0,
    this.valueLabel,
    this.maxDiscount,
    this.minTransaction,
    this.minHours,
    this.days = const [],
    this.daysLabel,
    this.sports = const [],
    this.startTime,
    this.endTime,
    this.timeLabel,
    this.startDate,
    this.endDate,
    this.periodLabel,
    this.quota,
    this.usedCount = 0,
    this.remainingQuota,
    this.isGlobal = false,
    this.venueId,
    this.venueName,
    this.venueIds = const [],
    this.terms,
    this.status,
    this.displayStatus,
    this.url,
  });

  final int id;
  final String name;
  final String? slug;
  final String? description;
  final String? bannerUrl;
  final String type;
  final String? typeLabel;
  final int value;
  final String? valueLabel;
  final int? maxDiscount;
  final int? minTransaction;
  final int? minHours;
  final List<String> days;
  final String? daysLabel;
  final List<String> sports;
  final String? startTime;
  final String? endTime;
  final String? timeLabel;
  final String? startDate;
  final String? endDate;
  final String? periodLabel;
  final int? quota;
  final int usedCount;
  final int? remainingQuota;
  final bool isGlobal;
  final int? venueId;
  final String? venueName;
  final List<int> venueIds;
  final String? terms;
  final String? status;
  final String? displayStatus;
  final String? url;

  factory PromoModel.fromJson(Map<String, dynamic> json) {
    final rawBanner = _asStringOrNull(json['banner_url']);
    return PromoModel(
      id: _asInt(json['id']),
      name: _asString(json['name']).isEmpty ? 'Promo' : _asString(json['name']),
      slug: _asStringOrNull(json['slug']),
      description: _asStringOrNull(json['description']),
      bannerUrl: ApiConfig.resolveMediaUrl(rawBanner),
      type: _asString(json['type']),
      typeLabel: _asStringOrNull(json['type_label']),
      value: _asInt(json['value']),
      valueLabel: _asStringOrNull(json['value_label']),
      maxDiscount: _asIntOrNull(json['max_discount']),
      minTransaction: _asIntOrNull(json['min_transaction']),
      minHours: _asIntOrNull(json['min_hours']),
      days: _asStringList(json['days']),
      daysLabel: _asStringOrNull(json['days_label']),
      sports: _asStringList(json['sports']),
      startTime: _asStringOrNull(json['start_time']),
      endTime: _asStringOrNull(json['end_time']),
      timeLabel: _asStringOrNull(json['time_label']),
      startDate: _asStringOrNull(json['start_date']),
      endDate: _asStringOrNull(json['end_date']),
      periodLabel: _asStringOrNull(json['period_label']),
      quota: _asIntOrNull(json['quota']),
      usedCount: _asInt(json['used_count']),
      remainingQuota: _asIntOrNull(json['remaining_quota']),
      isGlobal: json['is_global'] == true,
      venueId: _asIntOrNull(json['venue_id']),
      venueName: _asStringOrNull(json['venue_name']),
      venueIds: (json['venue_ids'] as List? ?? const [])
          .map((e) => _asIntOrNull(e))
          .whereType<int>()
          .toList(),
      terms: _asStringOrNull(json['terms']),
      status: _asStringOrNull(json['status']),
      displayStatus: _asStringOrNull(json['display_status']),
      url: _asStringOrNull(json['url']),
    );
  }

  bool get isFreeHour => type == 'free_hour';
  bool get hasQuota => quota != null;
  bool get isQuotaExhausted => remainingQuota != null && remainingQuota! <= 0;

  String get scopeLabel {
    if (venueName != null && venueName!.isNotEmpty) return venueName!;
    return isGlobal ? 'Global ARENASPORTS' : 'Venue';
  }
}

class PromoCandidateModel {
  const PromoCandidateModel({
    required this.promoId,
    required this.name,
    required this.type,
    this.typeLabel,
    this.valueLabel,
    required this.discount,
    required this.total,
    required this.bonusHours,
    this.label,
  });

  final int promoId;
  final String name;
  final String type;
  final String? typeLabel;
  final String? valueLabel;
  final int discount;
  final int total;
  final int bonusHours;
  final String? label;

  factory PromoCandidateModel.fromJson(Map<String, dynamic> json) {
    return PromoCandidateModel(
      promoId: _asInt(json['promo_id']),
      name: _asString(json['name']),
      type: _asString(json['type']),
      typeLabel: _asStringOrNull(json['type_label']),
      valueLabel: _asStringOrNull(json['value_label']),
      discount: _asInt(json['discount']),
      total: _asInt(json['total']),
      bonusHours: _asInt(json['bonus_hours']),
      label: _asStringOrNull(json['label']),
    );
  }
}

class PromoQuoteModel {
  const PromoQuoteModel({
    required this.baseTotal,
    required this.originalTotal,
    required this.discount,
    required this.total,
    required this.bonusHours,
    this.bonusSlots = const [],
    this.promoId,
    this.label,
    this.candidates = const [],
  });

  final int baseTotal;
  final int originalTotal;
  final int discount;
  final int total;
  final int bonusHours;
  final List<Map<String, String>> bonusSlots;
  final int? promoId;
  final String? label;
  final List<PromoCandidateModel> candidates;

  factory PromoQuoteModel.fromJson(Map<String, dynamic> json) {
    final bonusSlots = (json['bonus_slots'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => {
              'start_time': _asString(e['start_time']),
              'end_time': _asString(e['end_time']),
            })
        .where((e) => (e['start_time'] ?? '').isNotEmpty)
        .toList();
    return PromoQuoteModel(
      baseTotal: _asInt(json['base_total']),
      originalTotal: _asInt(json['original_total']),
      discount: _asInt(json['discount']),
      total: _asInt(json['total']),
      bonusHours: _asInt(json['bonus_hours']),
      bonusSlots: bonusSlots,
      promoId: _asIntOrNull(json['promo_id']),
      label: _asStringOrNull(json['label']),
      candidates: (json['candidates'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => PromoCandidateModel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  bool get hasDiscount => discount > 0;
  bool get hasBonus => bonusHours > 0;
  bool get hasPromo => promoId != null;
}

class PriceBreakdownModel {
  const PriceBreakdownModel({
    required this.originalPrice,
    required this.discountAmount,
    required this.totalPrice,
    required this.bonusHours,
  });

  final int originalPrice;
  final int discountAmount;
  final int totalPrice;
  final int bonusHours;

  factory PriceBreakdownModel.fromJson(Map<String, dynamic> json) {
    return PriceBreakdownModel(
      originalPrice: _asInt(json['original_price']),
      discountAmount: _asInt(json['discount_amount']),
      totalPrice: _asInt(json['total_price']),
      bonusHours: _asInt(json['bonus_hours']),
    );
  }

  bool get hasDiscount => discountAmount > 0;
  bool get hasBonus => bonusHours > 0;
}
