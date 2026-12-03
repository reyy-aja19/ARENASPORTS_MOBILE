import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class VenueApplicationDraftService {
  static String _key(int? userId) => 'venue_application_draft_${userId ?? 'guest'}';

  static Future<void> save(int? userId, Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = {
      ...data,
      'saved_at': DateTime.now().toIso8601String(),
    };
    await prefs.setString(_key(userId), jsonEncode(payload));
  }

  static Future<Map<String, dynamic>?> load(int? userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(userId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static Future<void> clear(int? userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(userId));
  }
}
