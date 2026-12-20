import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';

class VenueGeocodeResult {
  const VenueGeocodeResult({
    required this.name,
    required this.displayName,
    required this.lat,
    required this.lon,
    this.source,
    this.type,
  });

  final String name;
  final String displayName;
  final double lat;
  final double lon;
  final String? source;
  final String? type;

  factory VenueGeocodeResult.fromJson(Map<String, dynamic> json) {
    final display = (json['display_name'] ?? json['name'] ?? 'Lokasi').toString().trim();
    final rawName = (json['name'] ?? '').toString().trim();
    final name = rawName.isNotEmpty
        ? rawName
        : (display.contains(',') ? display.split(',').first.trim() : display);

    return VenueGeocodeResult(
      name: name.isNotEmpty ? name : 'Lokasi',
      displayName: display.isNotEmpty ? display : name,
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      source: json['source']?.toString(),
      type: json['type']?.toString(),
    );
  }
}

class VenueGeocodingService {
  VenueGeocodingService._();

  static final VenueGeocodingService instance = VenueGeocodingService._();

  /// Mencari lokasi melalui endpoint backend `venue-geocoding.search`.
  Future<List<VenueGeocodeResult>> search({
    required String query,
    String? city,
    String? province,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.length < 2) {
      return const [];
    }

    final contextParts = [
      if (city != null && city.trim().isNotEmpty) city.trim(),
      if (province != null && province.trim().isNotEmpty) province.trim(),
    ];

    try {
      final data = await ApiClient.instance.get(
        '/venue-geocoding/search',
        query: {
          'q': cleanQuery,
          if (contextParts.isNotEmpty) 'context': contextParts.join(', '),
        },
      );

      final rawResults = data is Map
          ? data['results']
          : (data is List ? data : null);

      if (rawResults is List) {
        final mapped = rawResults
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .where((item) => item['lat'] is num && item['lon'] is num)
            .map(VenueGeocodeResult.fromJson)
            .toList();
        if (mapped.isNotEmpty) return mapped;
      }
    } catch (_) {
      // Fallback ke OpenStreetMap Nominatim jika endpoint backend tidak tersedia.
    }

    return _searchNominatim(cleanQuery, contextParts: contextParts);
  }

  Future<List<VenueGeocodeResult>> _searchNominatim(
    String query, {
    required List<String> contextParts,
  }) async {
    final fullQuery = contextParts.isNotEmpty
        ? '$query, ${contextParts.join(', ')}, Indonesia'
        : '$query, Indonesia';
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': fullQuery,
      'format': 'jsonv2',
      'limit': '6',
      'countrycodes': 'id',
    });
    final res = await http.get(
      uri,
      headers: const {'User-Agent': 'ArenaSportsMobile/1.0'},
    ).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw const ApiException('Gagal mencari lokasi.');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const [];
    return decoded.whereType<Map>().map((raw) {
      final lat = double.tryParse('${raw['lat'] ?? ''}');
      final lon = double.tryParse('${raw['lon'] ?? ''}');
      if (lat == null || lon == null) return null;
      final display = (raw['display_name'] ?? 'Lokasi').toString().trim();
      final name = (raw['name'] ?? '').toString().trim();
      return VenueGeocodeResult(
        name: name.isNotEmpty ? name : display.split(',').first.trim(),
        displayName: display,
        lat: lat,
        lon: lon,
        source: 'nominatim',
      );
    }).whereType<VenueGeocodeResult>().toList();
  }
}
