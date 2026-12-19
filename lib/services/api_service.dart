import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/booking_model.dart';
import '../models/field_model.dart';
import '../models/notification_model.dart';
import '../models/popup_banner_model.dart';
import '../models/promo_model.dart';
import 'api_client.dart';
import 'session_service.dart';

/// Satu slot jam pada jadwal lapangan.
class AvailabilitySlot {
  const AvailabilitySlot({
    required this.startTime,
    required this.endTime,
    required this.available,
    this.price = 0,
  });

  final String startTime;
  final String endTime;
  final bool available;
  final int price;

  factory AvailabilitySlot.fromJson(Map<String, dynamic> json) {
    return AvailabilitySlot(
      startTime: json['start_time']?.toString() ?? '',
      endTime: json['end_time']?.toString() ?? '',
      available: json['available'] == true,
      price: _asInt(json['price']),
    );
  }
}

class AvailabilityData {
  const AvailabilityData({
    required this.date,
    required this.opening,
    required this.closing,
    required this.slots,
    required this.price,
    this.promos = const [],
    this.promoQuote,
  });

  final String date;
  final String opening;
  final String closing;
  final List<AvailabilitySlot> slots;
  final int price;
  final List<PromoModel> promos;
  final PromoQuoteModel? promoQuote;

  factory AvailabilityData.fromJson(Map<String, dynamic> json) {
    final quoteJson = json['promo_quote'];
    return AvailabilityData(
      date: json['date']?.toString() ?? '',
      opening: json['opening']?.toString() ?? '07:00',
      closing: json['closing']?.toString() ?? '23:00',
      slots: (json['slots'] as List? ?? [])
          .whereType<Map>()
          .map(
            (item) =>
                AvailabilitySlot.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      price: _asInt(json['price']),
      promos: (json['promos'] as List? ?? [])
          .whereType<Map>()
          .map((item) => PromoModel.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      promoQuote: quoteJson is Map
          ? PromoQuoteModel.fromJson(Map<String, dynamic>.from(quoteJson))
          : null,
    );
  }
}

class HomeData {
  const HomeData({required this.raw, required this.promos});

  final Map<String, dynamic> raw;
  final List<PromoModel> promos;
}

class VenueDetailData {
  const VenueDetailData({required this.venue, required this.promos});

  final FieldModel venue;
  final List<PromoModel> promos;
}

class PromoListData {
  const PromoListData({
    required this.promos,
    required this.total,
    required this.page,
    required this.perPage,
  });

  final List<PromoModel> promos;
  final int total;
  final int page;
  final int perPage;
}

/// Data transaksi Midtrans Snap dari backend.
class SnapTransaction {
  const SnapTransaction({
    required this.paymentId,
    required this.orderId,
    required this.snapToken,
    required this.redirectUrl,
    required this.clientKey,
    required this.isProduction,
  });

  final int paymentId;
  final String orderId;
  final String snapToken;
  final String redirectUrl;
  final String clientKey;
  final bool isProduction;

  factory SnapTransaction.fromJson(Map<String, dynamic> json) {
    return SnapTransaction(
      paymentId: _asInt(json['payment_id']),
      orderId: json['order_id']?.toString() ?? '',
      snapToken: json['snap_token']?.toString() ?? '',
      redirectUrl: json['redirect_url']?.toString() ?? '',
      clientKey: json['client_key']?.toString() ?? '',
      isProduction: json['is_production'] == true,
    );
  }
}

class BookingCreation {
  const BookingCreation({required this.booking, required this.requiresPayment});

  final BookingModel booking;
  final bool requiresPayment;
}

class ExtensionCreation {
  const ExtensionCreation({
    required this.extension,
    required this.requiresPayment,
    this.requiresAdminConfirmation = false,
    this.message,
  });

  final BookingExtensionModel extension;
  final bool requiresPayment;
  final bool requiresAdminConfirmation;
  final String? message;
}

class PaymentStatus {
  const PaymentStatus({
    required this.payment,
    required this.booking,
    required this.isPaid,
  });

  final PaymentModel? payment;
  final BookingModel? booking;
  final bool isPaid;

  factory PaymentStatus.fromJson(Map<String, dynamic> json) {
    return PaymentStatus(
      payment: json['payment'] is Map
          ? PaymentModel.fromJson(
              Map<String, dynamic>.from(json['payment'] as Map),
            )
          : null,
      booking: json['booking'] is Map
          ? BookingModel.fromJson(
              Map<String, dynamic>.from(json['booking'] as Map),
            )
          : null,
      isPaid: json['is_paid'] == true,
    );
  }
}

class TicketData {
  const TicketData({
    required this.booking,
    required this.ticketCode,
    required this.qrPayload,
  });

  final BookingModel booking;
  final String ticketCode;
  final String qrPayload;
}

class RewardsData {
  const RewardsData({
    required this.points,
    required this.rewards,
    required this.redemptions,
    this.totalSpentPoints = 0,
    this.totalRedeemed = 0,
    this.pointBalances = const [],
  });

  final int points;
  final int totalSpentPoints;
  final int totalRedeemed;
  final List<Map<String, dynamic>> pointBalances;
  final List<Map<String, dynamic>> rewards;
  final List<Map<String, dynamic>> redemptions;
}

/// Riwayat pembayaran dari GET /payments.
class PaymentHistory {
  const PaymentHistory({required this.payments, required this.total});

  final List<PaymentModel> payments;
  final int total;
}

/// Seluruh permintaan HTTP ke API Laravel ARENASPORTS untuk role user.
class ApiService {
  ApiService._();

  static final ApiService instance = ApiService._();

  Future<HomeData> home({double? lat, double? lng}) async {
    final data = await ApiClient.instance.get(
      '/home',
      query: _coords(lat, lng),
    );
    final map = _map(data);
    final user = map['user'];
    if (user is Map) {
      await SessionService.updateUser(Map<String, dynamic>.from(user));
    }
    final promos = (map['promos'] as List? ?? [])
        .whereType<Map>()
        .map((item) => PromoModel.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    return HomeData(raw: map, promos: promos);
  }

  Future<List<FieldModel>> venues({
    String? query,
    double? lat,
    double? lng,
  }) async {
    final params = <String, String>{
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      ..._coords(lat, lng),
    };
    final coords = _coords(lat, lng);
    final venuesFuture = ApiClient.instance.get(
      '/venues',
      query: params.isEmpty ? null : params,
      auth: false,
    );
    final courtsFuture = ApiClient.instance
        .get('/courts', query: coords.isEmpty ? null : coords, auth: false)
        .then<dynamic>((value) => value)
        .catchError((_) => null);
    final data = await venuesFuture;
    final rawVenues = _map(data)['venues'];
    if (rawVenues is! List) return <FieldModel>[];

    // Daftar /venues dari API tidak menyertakan harga & lapangan, sedangkan
    // datanya tersedia di /courts. Gabungkan per venue_id agar card dan filter
    // harga/tipe lapangan berfungsi.
    final courtsData = await courtsFuture;
    final rawCourts = courtsData == null ? null : _map(courtsData)['courts'];
    final courtsByVenue = <int, List<Map<String, dynamic>>>{};
    if (rawCourts is List) {
      for (final item in rawCourts.whereType<Map>()) {
        final court = Map<String, dynamic>.from(item);
        final venueId = _int(court['venue_id']);
        if (venueId <= 0) continue;
        courtsByVenue.putIfAbsent(venueId, () => []).add(court);
      }
    }

    return rawVenues.whereType<Map>().map((item) {
      final json = Map<String, dynamic>.from(item);
      final venueId = _int(json['id']);
      final courts = courtsByVenue[venueId];
      if (courts != null && courts.isNotEmpty) {
        json['courts'] = courts;
        if (_int(json['courts_count']) <= 0) {
          json['courts_count'] = courts.length;
        }
        if (_asInt(json['min_price']) <= 0) {
          var cheapest = 0;
          for (final court in courts) {
            for (final value in [court['price'], court['min_price']]) {
              final price = _asInt(value);
              if (price > 0 && (cheapest <= 0 || price < cheapest)) {
                cheapest = price;
              }
            }
          }
          if (cheapest > 0) json['min_price'] = cheapest;
        }
        if (_asDouble(json['rating']) <= 0) {
          var weightedTotal = 0.0;
          var totalReviews = 0;
          for (final court in courts) {
            final count = _asInt(court['review_count']);
            final rating = _asDouble(
              court['rating_average'] ?? court['rating'],
            );
            if (count > 0 && rating > 0) {
              weightedTotal += rating * count;
              totalReviews += count;
            }
          }
          if (totalReviews > 0) {
            json['rating'] = weightedTotal / totalReviews;
            json['review_count'] = totalReviews;
          }
        }
      }
      return FieldModel.fromJson(json);
    }).toList();
  }

  /// Venue berdekatan dengan koordinat pengguna (GET /chatbot/nearby-venues).
  Future<List<FieldModel>> nearbyVenues({double? lat, double? lng}) async {
    final data = await ApiClient.instance.get(
      '/chatbot/nearby-venues',
      query: _coords(lat, lng),
      auth: false,
    );
    final map = _map(data);
    return (map['venues'] as List? ?? [])
        .whereType<Map>()
        .map((item) => FieldModel.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<VenueDetailData> venueDetail(
    int venueId, {
    double? lat,
    double? lng,
  }) async {
    final data = await ApiClient.instance.get(
      '/venues/$venueId',
      query: _coords(lat, lng),
      auth: false,
    );
    final map = _map(data);
    final venue = FieldModel.fromJson(_map(map['venue']));
    final promos = (map['promos'] as List? ?? [])
        .whereType<Map>()
        .map((item) => PromoModel.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    return VenueDetailData(venue: venue, promos: promos);
  }

  Future<List<CourtModel>> courts({
    int? venueId,
    String? query,
    double? lat,
    double? lng,
  }) async {
    final params = <String, String>{
      if (venueId != null) 'venue_id': '$venueId',
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      ..._coords(lat, lng),
    };
    final data = await ApiClient.instance.get(
      '/courts',
      query: params.isEmpty ? null : params,
      auth: false,
    );
    final list = _map(data)['courts'];
    return list is List
        ? list
              .whereType<Map>()
              .map(
                (item) => CourtModel.fromJson(Map<String, dynamic>.from(item)),
              )
              .toList()
        : <CourtModel>[];
  }

  Future<CourtModel> courtDetail(int courtId) async {
    final data = await ApiClient.instance.get('/courts/$courtId', auth: false);
    return CourtModel.fromJson(_map(_map(data)['court']));
  }

  Future<AvailabilityData> availability(
    int courtId,
    String date, {
    String? startTime,
    int? hours,
    List<String>? selectedSlots,
    Object? promoId, // int, 'auto', or null
  }) async {
    final query = <String, dynamic>{
      'date': date,
      if (startTime != null && startTime.isNotEmpty) 'start_time': startTime,
      if (hours != null) 'hours': hours.toString(),
      if (promoId != null && promoId.toString().isNotEmpty)
        'promo_id': promoId.toString(),
      if (selectedSlots != null && selectedSlots.isNotEmpty)
        'selected_slots[]': selectedSlots,
    };
    final data = await ApiClient.instance.get(
      '/courts/$courtId/availability',
      query: query,
      auth: false,
    );
    return AvailabilityData.fromJson(_map(data));
  }

  Future<BookingCreation> createBooking({
    required int courtId,
    required String date,
    String? startTime,
    int? hours,
    List<String>? selectedSlots,
    required String paymentMethod,
    int? discountVoucherId,
    Object? promoId, // int, 'auto', or null
  }) async {
    final body = <String, dynamic>{
      'lapangan_id': courtId,
      'booking_date': date,
      if (selectedSlots != null && selectedSlots.isNotEmpty)
        'selected_slots': selectedSlots
      else ...{
        'start_time': ?startTime,
        'hours': ?hours,
      },
      'payment_method': paymentMethod,
      'discount_voucher_id': ?discountVoucherId,
      if (promoId != null && promoId.toString().isNotEmpty)
        'promo_id': promoId.toString(),
    };
    final data = await ApiClient.instance.post('/bookings', body: body);
    final map = _map(data);
    return BookingCreation(
      booking: BookingModel.fromJson(_map(map['booking'])),
      requiresPayment: map['requires_payment'] == true,
    );
  }

  Future<List<BookingModel>> bookings({String scope = 'all'}) async {
    final data = await ApiClient.instance.get(
      '/bookings',
      query: {'scope': scope},
    );
    if (data is List) return _bookingList(data);
    final map = _map(data);
    return _bookingList(
      map['bookings'] ?? map['data'] ?? map['items'] ?? const [],
    );
  }

  Future<BookingModel> bookingDetail(int bookingId) async {
    final data = await ApiClient.instance.get('/bookings/$bookingId');
    return BookingModel.fromJson(_map(_map(data)['booking']));
  }

  Future<List<BookingModel>> eligibleBookings() async {
    final data = await ApiClient.instance.get('/bookings/eligible');
    return _bookingList(_map(data)['bookings']);
  }

  Future<void> submitReview(
    int bookingId, {
    required int rating,
    required String message,
  }) async {
    await ApiClient.instance.post(
      '/bookings/$bookingId/review',
      body: {'rating': rating, 'message': message},
    );
  }

  Future<ExtensionCreation> requestExtension(
    int bookingId, {
    required int hours,
    int? playtimeVoucherId,
    String? paymentMethod,
  }) async {
    final data = await ApiClient.instance.post(
      '/bookings/$bookingId/extension',
      body: {
        'hours': hours,
        'playtime_voucher_id': ?playtimeVoucherId,
        if (playtimeVoucherId == null &&
            paymentMethod != null &&
            paymentMethod.trim().isNotEmpty)
          'payment_method': paymentMethod.trim(),
      },
    );
    final map = _map(data);
    return ExtensionCreation(
      extension: BookingExtensionModel.fromJson(_map(map['extension'])),
      requiresPayment:
          map['requires_payment'] == true ||
          map['requires_midtrans_payment'] == true,
      requiresAdminConfirmation:
          map['requires_admin_confirmation'] == true,
      message: map['message']?.toString().trim(),
    );
  }

  Future<BookingRescheduleModel> requestReschedule(
    int bookingId, {
    required String requestedDate,
    required String requestedStartTime,
    required String requestedEndTime,
    String? note,
  }) async {
    final data = await ApiClient.instance.post(
      '/bookings/$bookingId/reschedule',
      body: {
        'requested_date': requestedDate,
        'requested_start_time': requestedStartTime,
        'requested_end_time': requestedEndTime,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    final map = _map(data);
    return BookingRescheduleModel.fromJson(_map(map['reschedule']));
  }

  Future<TicketData> ticket(int bookingId) async {
    final data = await ApiClient.instance.get('/bookings/$bookingId/ticket');
    final map = _map(data);
    return TicketData(
      booking: BookingModel.fromJson(_map(map['booking'])),
      ticketCode: map['ticket_code']?.toString() ?? '',
      qrPayload: map['qr_payload']?.toString() ?? '',
    );
  }

  Future<SnapTransaction> checkoutBooking(int bookingId) async {
    final data = await ApiClient.instance.get('/bookings/$bookingId/payment');
    return SnapTransaction.fromJson(_map(data));
  }

  Future<SnapTransaction> checkoutExtension(int extensionId) async {
    final data = await ApiClient.instance.get(
      '/extensions/$extensionId/payment',
    );
    return SnapTransaction.fromJson(_map(data));
  }

  Future<PaymentStatus> paymentStatus(int paymentId) async {
    final data = await ApiClient.instance.get('/payments/$paymentId/status');
    return PaymentStatus.fromJson(_map(data));
  }

  /// Riwayat pembayaran per pengguna (GET /payments).
  Future<PaymentHistory> paymentHistory() async {
    final data = await ApiClient.instance.get('/payments');
    final map = _map(data);
    return PaymentHistory(
      payments: (map['payments'] as List? ?? [])
          .whereType<Map>()
          .map((item) => PaymentModel.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      total: _int(map['total']),
    );
  }

  Future<void> cancelBooking(int bookingId) async {
    await ApiClient.instance.post('/bookings/$bookingId/cancel');
  }

  Future<RewardsData> rewards() async {
    final data = await ApiClient.instance.get('/rewards');
    final map = _map(data);
    return RewardsData(
      points: _int(map['points']),
      totalSpentPoints: _int(map['total_spent_points']),
      totalRedeemed: _int(map['total_redeemed']),
      pointBalances: _mapList(map['point_balances']),
      rewards: _mapList(map['rewards']),
      redemptions: _mapList(map['redemptions']),
    );
  }

  Future<Map<String, dynamic>> redeemReward(int rewardId) async {
    final data = await ApiClient.instance.post('/rewards/$rewardId/redeem');
    final map = _map(data);
    final points = _int(map['points']);
    await SessionService.updateUser({'points': points});
    return map;
  }

  Future<NotificationPage> notifications({
    int page = 1,
    int perPage = 30,
  }) async {
    final data = await ApiClient.instance.get(
      '/notifications',
      query: {'page': '$page', 'per_page': '$perPage'},
    );
    final map = _map(data);
    return NotificationPage(
      notifications: (map['notifications'] as List? ?? [])
          .whereType<Map>()
          .map(
            (item) =>
                NotificationModel.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      unreadCount: _int(map['unread_count']),
      currentPage: _int(map['current_page']),
      lastPage: _int(map['last_page']),
      total: _int(map['total']),
    );
  }

  Future<void> markNotificationRead(String id) async {
    await ApiClient.instance.post('/notifications/$id/read');
  }

  Future<void> markAllNotificationsRead() async {
    await ApiClient.instance.post('/notifications/read-all');
  }

  Future<void> deleteNotification(String id) async {
    await ApiClient.instance.delete('/notifications/$id');
  }

  Future<void> clearNotifications() async {
    await ApiClient.instance.delete('/notifications');
  }

  Future<PromoListData> promos({
    int? venueId,
    String? type,
    String? q,
    int page = 1,
    int perPage = 20,
  }) async {
    final data = await ApiClient.instance.get(
      '/promos',
      query: {
        if (venueId != null) 'venue_id': venueId.toString(),
        if (type != null && type.isNotEmpty) 'type': type,
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        'page': page.toString(),
        'per_page': perPage.toString(),
      },
      auth: false,
    );
    final map = _map(data);
    final items = (map['promos'] as List? ?? [])
        .whereType<Map>()
        .map((item) => PromoModel.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    return PromoListData(
      promos: items,
      total: _int(map['total']),
      page: _int(map['page']) == 0 ? page : _int(map['page']),
      perPage: _int(map['per_page']) == 0 ? perPage : _int(map['per_page']),
    );
  }

  Future<PromoModel> promoDetail(int promoId) async {
    final data = await ApiClient.instance.get('/promos/$promoId', auth: false);
    final map = _map(data);
    return PromoModel.fromJson(_map(map['promo']));
  }

  /// Popup banner promo/event untuk Home Screen.
  /// Gagal diam-diam (koneksi/timeout/data kosong) agar tidak mengganggu UX.
  Future<List<PopupBanner>> popupBanners() async {
    try {
      final data = await ApiClient.instance.get(
        '/mobile/popup-banners',
        auth: false,
      );
      final list = data is List
          ? data
          : (data is Map ? (data['data'] as List? ?? const []) : const []);
      return list
          .whereType<Map>()
          .map((item) => PopupBanner.fromJson(Map<String, dynamic>.from(item)))
          .where((banner) => banner.id > 0 && banner.targetId > 0)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> registerDeviceToken({
    required String token,
    String? platform,
    String? deviceName,
  }) async {
    await ApiClient.instance.post(
      '/device-tokens',
      body: {'token': token, 'platform': ?platform, 'device_name': ?deviceName},
    );
  }

  Future<void> unregisterDeviceToken(String token) async {
    try {
      await ApiClient.instance.delete('/device-tokens', body: {'token': token});
    } catch (_) {
      // Token lokal tetap bisa dibersihkan meski server gagal.
    }
  }

  Future<Map<String, dynamic>> profile() async {
    final data = await ApiClient.instance.get('/profile');
    final map = _map(data);
    final user = map['user'];
    if (user is Map) {
      await SessionService.updateUser(Map<String, dynamic>.from(user));
    }
    return map;
  }

  Future<Map<String, dynamic>> updateProfile({
    required String name,
    String? email,
    String? phone,
    String? photoPath,
    Uint8List? photoBytes,
    String? photoName,
    bool removePhoto = false,
  }) async {
    final files = <http.MultipartFile>[];
    if (photoBytes != null && photoBytes.isNotEmpty) {
      files.add(
        http.MultipartFile.fromBytes(
          'profile_photo',
          photoBytes,
          filename: photoName ?? 'profile.jpg',
        ),
      );
    } else if (photoPath != null && photoPath.isNotEmpty) {
      files.add(
        await ApiClient.instance.fileFromPath('profile_photo', photoPath),
      );
    }

    final data = await ApiClient.instance.multipart(
      '/profile',
      fields: {
        'name': name,
        'email': ?email,
        'phone': ?phone,
        if (removePhoto) 'remove_photo': true,
      },
      files: files,
    );
    final map = _map(data);
    final user = map['user'];
    if (user is Map) {
      await SessionService.updateUser(Map<String, dynamic>.from(user));
    }
    return map;
  }

  Future<Map<String, dynamic>> venueApplication() async {
    final data = await ApiClient.instance.get('/venue-application');
    return _map(data);
  }

  Future<Map<String, dynamic>> submitVenueApplication({
    required Map<String, dynamic> fields,
    Map<String, String> documentPaths = const {},
    List<String> courtPhotos = const [],
  }) async {
    final files = <http.MultipartFile>[];
    for (final entry in documentPaths.entries) {
      if (entry.value.isEmpty) continue;
      files.add(await ApiClient.instance.fileFromPath(entry.key, entry.value));
    }
    for (var index = 0; index < courtPhotos.length; index++) {
      final path = courtPhotos[index];
      if (path.isEmpty) continue;
      files.add(
        await ApiClient.instance.fileFromPath('court_photos[$index]', path),
      );
    }

    final data = await ApiClient.instance.multipart(
      '/venue-application',
      fields: fields,
      files: files,
    );
    return _map(data);
  }

  Future<Map<String, dynamic>> chatbot(
    String message, {
    double? latitude,
    double? longitude,
  }) async {
    final data = await ApiClient.instance.post(
      '/chatbot',
      auth: false,
      body: {
        'message': message,
        'prompt': message,
        'latitude': ?latitude,
        'longitude': ?longitude,
        'lat': ?latitude,
        'lng': ?longitude,
      },
    );
    return _map(data);
  }

  Map<String, String> _coords(double? lat, double? lng) {
    return {
      if (lat != null) 'lat': lat.toString(),
      if (lng != null) 'lng': lng.toString(),
    };
  }

  List<BookingModel> _bookingList(dynamic value) {
    if (value is! List) return <BookingModel>[];
    return value
        .whereType<Map>()
        .map((item) => BookingModel.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  List<Map<String, dynamic>> _mapList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Map<String, dynamic> _map(dynamic value) {
    return value is Map ? Map<String, dynamic>.from(value) : {};
  }

  int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class NotificationPage {
  const NotificationPage({
    required this.notifications,
    required this.unreadCount,
    required this.currentPage,
    required this.lastPage,
    required this.total,
  });

  final List<NotificationModel> notifications;
  final int unreadCount;
  final int currentPage;
  final int lastPage;
  final int total;
}

int _asInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
