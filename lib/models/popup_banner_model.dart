import '../config/api_config.dart';

int _asInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

String _asString(dynamic value) => value?.toString().trim() ?? '';

String? _asStringOrNull(dynamic value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty || text.toLowerCase() == 'null') return null;
  return text;
}

class PopupBanner {
  const PopupBanner({
    required this.id,
    required this.type,
    required this.title,
    this.description,
    this.imageUrl,
    required this.targetId,
    this.createdAt,
  });

  final int id;
  final String type;
  final String title;
  final String? description;
  final String? imageUrl;
  final int targetId;
  final DateTime? createdAt;

  factory PopupBanner.fromJson(Map<String, dynamic> json) {
    final rawImage = _asStringOrNull(json['image_url']);
    return PopupBanner(
      id: _asInt(json['id']),
      type: _asString(json['type']).toLowerCase(),
      title: _asString(json['title']).isEmpty
          ? 'Info ArenaSports'
          : _asString(json['title']),
      description: _asStringOrNull(json['description']),
      imageUrl: ApiConfig.resolveMediaUrl(rawImage),
      targetId: _asInt(json['target_id']),
      createdAt: DateTime.tryParse(_asString(json['created_at'])),
    );
  }

  bool get isPromo => type == 'promo';
  bool get isEvent => type == 'event';

  String get badgeLabel => isPromo ? 'PROMO' : 'EVENT';

  /// Key anti-spam harian: seen_popup_{type}_{id}_{YYYY-MM-DD}
  String seenKey(DateTime day) {
    final y = day.year.toString().padLeft(4, '0');
    final m = day.month.toString().padLeft(2, '0');
    final d = day.day.toString().padLeft(2, '0');
    return 'seen_popup_${type}_${id}_$y-$m-$d';
  }
}
