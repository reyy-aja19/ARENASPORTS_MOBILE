import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../app_navigator.dart';
import '../firebase_options.dart';
import '../screens/match_detail_screen.dart';
import '../screens/promo_detail_screen.dart';
import '../services/match_api.dart';
import 'api_service.dart';
import 'session_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (_) {
    await Firebase.initializeApp();
  }
  await PushNotificationService.ensureInitializedForBackground();
  // Saat background/terminated, payload FCM yang berisi "notification" sudah ditampilkan
  // otomatis oleh OS Android. Jangan tampilkan ulang untuk menghindari notifikasi ganda.
  final hasNotificationPayload = message.notification != null;
  if (!hasNotificationPayload) {
    await PushNotificationService.showRemoteNotification(message);
  }
}

class PushNotificationService {
  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static String? _lastToken;
  static String? _lastRegisteredToken;
  static int? _lastRegisteredUserId;
  static final Set<String> _shownMessageIds = <String>{};
  static String? _lastNavigationKey;
  static DateTime? _lastNavigationAt;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'arenasports_channel',
    'ARENASPORTS',
    description: 'Notifikasi booking, pembayaran, event, dan informasi.',
    importance: Importance.high,
  );

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    await _local.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        _handleNotificationTapPayload(response.payload);
      },
    );

    await _requestPermission();
    await _ensureChannel();

    if (!kIsWeb) {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    }

    try {
      FirebaseMessaging.onMessage.listen((message) async {
        // Foreground: tampilkan local notif sekali per messageId.
        await showRemoteNotification(message, dedupeKey: message.messageId);
      });

      // Handle tap when app opened from background/terminated by notification
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        handleMessageNavigation(message.data);
      });
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        handleMessageNavigation(initial.data);
      }

      FirebaseMessaging.instance.onTokenRefresh.listen((token) async {
        _lastToken = token;
        await registerTokenIfPossible();
      });

      try {
        _lastToken = await FirebaseMessaging.instance.getToken();
      } catch (e) {
        debugPrint('Gagal mendapatkan FCM token: $e');
      }
    } catch (e) {
      debugPrint('Firebase Messaging tidak aktif pada platform ini: $e');
    }
  }

  static Future<void> ensureInitializedForBackground() async {
    if (_initialized) return;
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings();
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    await _local.initialize(settings);
    await _ensureChannel();
    _initialized = true;
  }

  static Future<void> _ensureChannel() async {
    final androidImpl = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidImpl?.createNotificationChannel(_channel);
  }

  static Future<void> _requestPermission() async {
    if (kIsWeb) {
      // Firebase Messaging web membutuhkan service worker + VAPID key.
      // Jangan blok startup bila belum dikonfigurasi.
      return;
    }

    final androidImpl = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidImpl?.requestNotificationsPermission();

    await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  static int _notificationId(String? dedupeKey, String title, String body) {
    final seed = (dedupeKey != null && dedupeKey.trim().isNotEmpty)
        ? dedupeKey.trim()
        : '$title|$body';
    // Stable positive 31-bit id to avoid duplicate display from same key.
    var hash = 0;
    for (final code in seed.codeUnits) {
      hash = ((hash * 31) + code) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static bool _markShown(String? dedupeKey) {
    final key = dedupeKey?.trim();
    if (key == null || key.isEmpty) return true;
    if (_shownMessageIds.contains(key)) return false;
    _shownMessageIds.add(key);
    if (_shownMessageIds.length > 300) {
      _shownMessageIds.remove(_shownMessageIds.first);
    }
    return true;
  }

  static Future<void> showLocalNotification({
    required String title,
    String? body,
    String? payload,
    String? dedupeKey,
  }) async {
    final safeTitle = title.trim().isEmpty ? 'ARENASPORTS' : title.trim();
    final safeBody = (body ?? '').trim();
    if (safeBody.isEmpty && safeTitle == 'ARENASPORTS') {
      // Hindari notifikasi kosong/tanpa isi yang jelas.
      return;
    }

    const androidDetails = AndroidNotificationDetails(
      'arenasports_channel',
      'ARENASPORTS',
      channelDescription: 'Notifikasi booking, event, dan informasi.',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );
    const iosDetails = DarwinNotificationDetails();
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _local.show(
      _notificationId(dedupeKey, safeTitle, safeBody),
      safeTitle,
      safeBody.isEmpty ? null : safeBody,
      details,
      payload: payload,
    );
  }

  static Future<void> showRemoteNotification(
    RemoteMessage message, {
    String? dedupeKey,
  }) async {
    final notification = message.notification;
    final title = (notification?.title ??
            message.data['title']?.toString() ??
            '')
        .trim();
    final body = (notification?.body ??
            message.data['body']?.toString() ??
            message.data['message']?.toString() ??
            '')
        .trim();

    // Payload tidak valid/kosong: jangan tampilkan notif kosong.
    if (title.isEmpty && body.isEmpty) return;

    final effectiveKey = (dedupeKey ?? message.messageId)?.trim();
    if (!_markShown(effectiveKey)) return;

    final payload = jsonEncode(
      message.data.map((k, v) => MapEntry(k.toString(), v?.toString())),
    );
    await showLocalNotification(
      title: title.isEmpty ? 'ARENASPORTS' : title,
      body: body,
      payload: payload,
      dedupeKey: effectiveKey,
    );
  }

  static void _handleNotificationTapPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        handleMessageNavigation(Map<String, dynamic>.from(decoded));
        return;
      }
    } catch (_) {}
    // Fallback: payload lama berupa URL string.
    handleMessageNavigation({'url': payload});
  }

  /// Arahkan user ke halaman yang sesuai berdasarkan payload FCM.
  /// Prioritas payload: `action` -> `type` -> `url`.
  static void handleMessageNavigation(Map<String, dynamic> data) {
    final action = (data['action'] ?? '').toString().trim().toLowerCase();
    final type = (data['type'] ?? '').toString().trim().toLowerCase();
    final url = (data['url'] ?? '').toString().trim();
    final urlLower = url.toLowerCase();
    final referenceId = (data['reference_id'] ?? '').toString().trim();
    final bookingId = (data['booking_id'] ?? referenceId).toString().trim();
    final openMatchId = (data['open_match_id'] ?? (type.contains('open_match') || type.contains('event') ? referenceId : '')).toString().trim();
    final promoId = (data['promo_id'] ?? (type.contains('promo') ? referenceId : '')).toString().trim();

    final nav = appNavigatorKey.currentState;
    if (nav == null) return;

    final key = '$action|$type|$referenceId|$urlLower|$bookingId|$openMatchId|$promoId';
    final now = DateTime.now();
    if (_lastNavigationKey == key &&
        _lastNavigationAt != null &&
        now.difference(_lastNavigationAt!) < const Duration(seconds: 1)) {
      return;
    }
    _lastNavigationKey = key;
    _lastNavigationAt = now;

    final haystack = <String>[
      if (action.isNotEmpty) action,
      if (type.isNotEmpty) type,
      if (urlLower.isNotEmpty) urlLower,
    ];
    bool matches(List<String> keywords) => haystack.any((value) => keywords.any(value.contains));
    bool urlMatches(List<String> keywords) => keywords.any(urlLower.contains);

    // Booking, pembayaran, perpanjangan, pengingat, perubahan jadwal, expired -> riwayat booking.
    if (matches(const [
          'booking',
          'payment',
          'pembayaran',
          'extension',
          'perpanjangan',
          'reminder',
          'reschedule',
          'expired',
          'dibatalkan',
        ]) ||
        urlMatches(const ['/bookings', '/pembayaran', '/booking'])) {
      nav.pushNamed(
        '/history',
        arguments: {
          if (bookingId.isNotEmpty) 'initialBookingId': bookingId,
          if (action.isNotEmpty) 'action': action,
        },
      );
      return;
    }

    // Promo -> detail promo.
    if (matches(const ['promo']) || urlMatches(const ['/promo'])) {
      final id = int.tryParse(promoId.isNotEmpty ? promoId : referenceId);
      if (id != null && id > 0) {
        nav.pushNamed('/home');
        nav.push(MaterialPageRoute(builder: (_) => PromoDetailScreen(promoId: id)));
        return;
      }
      nav.pushNamed('/home');
      return;
    }

    // Open match / event -> detail bila ID tersedia.
    if (matches(const ['open_match', 'openmatch', 'event', 'match']) ||
        urlMatches(const ['open-match', 'openmatch', 'event'])) {
      final id = int.tryParse(openMatchId.isNotEmpty ? openMatchId : referenceId);
      if (id != null && id > 0) {
        _openMatchDetail(id);
        return;
      }
      nav.pushNamed('/home');
      return;
    }

    // Reward/poin/venue -> beranda.
    if (matches(const ['reward', 'redemption', 'point', 'poin', 'venue']) ||
        urlMatches(const ['reward', 'poin', '/venue'])) {
      nav.pushNamed('/home');
      return;
    }

    nav.pushNamed('/home');
  }

  static Future<void> _openMatchDetail(int matchId) async {
    final nav = appNavigatorKey.currentState;
    if (nav == null) return;
    nav.pushNamed('/home');
    try {
      final match = await MatchApi.matchDetail(matchId);
      final navigator = appNavigatorKey.currentState;
      if (navigator == null) return;
      navigator.push(MaterialPageRoute(builder: (_) => MatchDetailScreen(match: match)));
    } catch (_) {
      // Fallback: user tetap di home.
    }
  }

  static String _platformName() {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.linux:
        return 'linux';
      default:
        return 'unknown';
    }
  }

  static Future<void> registerTokenIfPossible() async {
    try {
      final userId = await SessionService.userId();
      String? token = _lastToken;
      if (token == null || token.isEmpty) {
        try {
          token = await FirebaseMessaging.instance.getToken();
        } catch (_) {
          token = null;
        }
      }
      _lastToken = token;
      if (userId == null || token == null || token.isEmpty) return;
      if (_lastRegisteredUserId == userId && _lastRegisteredToken == token) {
        return;
      }

      await ApiService.instance.registerDeviceToken(
        token: token,
        platform: _platformName(),
        deviceName: kIsWeb ? 'flutter-web' : 'flutter-mobile',
      );
      _lastRegisteredUserId = userId;
      _lastRegisteredToken = token;
    } catch (e) {
      debugPrint('Gagal register FCM token: $e');
    }
  }

  static Future<void> unregisterCurrentToken() async {
    String? token = _lastToken;
    if (token == null || token.isEmpty) {
      try {
        token = await FirebaseMessaging.instance.getToken();
      } catch (_) {
        token = null;
      }
    }
    if (token == null || token.isEmpty) return;
    try {
      await ApiService.instance.unregisterDeviceToken(token);
    } catch (_) {
      // Abaikan: logout lokal tetap harus berjalan.
    } finally {
      if (_lastRegisteredToken == token || _lastRegisteredToken == null) {
        _lastRegisteredToken = null;
        _lastRegisteredUserId = null;
      }
    }
  }

  static Future<void> dispose() async {
    _lastRegisteredToken = null;
    _lastRegisteredUserId = null;
  }
}
