import 'field_model.dart';
import 'promo_model.dart';

class PaymentModel {
  final int id;
  final String method;
  final int amount;
  final String status;
  final DateTime? paidAt;
  final DateTime? expiresAt;
  final String? transactionId;
  final String? midtransOrderId;
  final bool hasSnapToken;
  final int? bookingExtensionId;

  const PaymentModel({
    required this.id,
    required this.method,
    required this.amount,
    required this.status,
    this.paidAt,
    this.expiresAt,
    this.transactionId,
    this.midtransOrderId,
    this.hasSnapToken = false,
    this.bookingExtensionId,
  });

  bool get isPaid => const {
    'lunas',
    'selesai',
    'settlement',
    'capture',
    'success',
    'paid',
  }.contains(status.toLowerCase());

  bool get isCash => method.toLowerCase() == 'cash';

  String get statusLabel {
    switch (status.toLowerCase()) {
      case 'lunas':
      case 'selesai':
      case 'settlement':
      case 'capture':
      case 'success':
      case 'paid':
        return 'Lunas';
      case 'menunggu':
      case 'pending':
      case 'unpaid':
        return 'Menunggu Pembayaran';
      case 'menunggu_konfirmasi':
      case 'waiting_confirmation':
      case 'processing':
      case 'konfirmasi':
        return 'Menunggu Konfirmasi';
      case 'expired':
      case 'kadaluarsa':
      case 'expire':
        return 'Kedaluwarsa';
      case 'dibatalkan':
      case 'batal':
      case 'cancelled':
      case 'deny':
      case 'failed':
      case 'failure':
        return 'Dibatalkan';
      case 'dp':
        return 'DP Dibayar';
      default:
        final text = status.trim();
        if (text.isEmpty) return '-';
        return text[0].toUpperCase() + text.substring(1);
    }
  }

  factory PaymentModel.fromJson(Map<String, dynamic> json) {
    return PaymentModel(
      id: _int(json['id']),
      method: _string(json['method']) ?? 'Cash',
      amount: _int(json['amount']),
      status: _string(json['status']) ?? 'Menunggu',
      paidAt: _date(json['paid_at']),
      expiresAt: _date(
        json['expires_at'] ??
            json['expired_at'] ??
            json['payment_expires_at'] ??
            json['expiry_time'],
      ),
      transactionId: _string(json['transaction_id']),
      midtransOrderId: _string(json['midtrans_order_id']),
      hasSnapToken: json['has_snap_token'] == true,
      bookingExtensionId: json['booking_extension_id'] == null
          ? null
          : _int(json['booking_extension_id']),
    );
  }
}

class BookingExtensionModel {
  final int id;
  final int hours;
  final String previousEndTime;
  final String newEndTime;
  final int amount;
  final String status;
  final String? note;
  final PaymentModel? payment;
  final DateTime? createdAt;
  final DateTime? expiredAt;

  const BookingExtensionModel({
    required this.id,
    required this.hours,
    required this.previousEndTime,
    required this.newEndTime,
    required this.amount,
    required this.status,
    this.note,
    this.payment,
    this.createdAt,
    this.expiredAt,
  });

  String get paymentMethod => (payment?.method ?? '').trim();

  bool get isCash =>
      const {'cash', 'tunai'}.contains(paymentMethod.toLowerCase());

  bool get isWaitingPayment {
    final value = status.trim().toLowerCase();
    final waiting = value.contains('menunggu') || value == 'pending';
    if (!waiting) return false;
    if (payment?.isPaid == true) return false;
    final method = paymentMethod.toLowerCase();
    return method == 'midtrans' || method == 'cash' || method == 'tunai';
  }

  /// Batas pembayaran perpanjangan (aturan web): 10 menit.
  DateTime? get paymentExpiresAt {
    final base = createdAt;
    if (base != null) {
      return base.add(const Duration(minutes: 10));
    }
    return expiredAt ?? payment?.expiresAt;
  }

  factory BookingExtensionModel.fromJson(Map<String, dynamic> json) {
    return BookingExtensionModel(
      id: _int(json['id']),
      hours: _int(json['hours']),
      previousEndTime: _string(json['previous_end_time']) ?? '-',
      newEndTime: _string(json['new_end_time']) ?? '-',
      amount: _int(json['amount']),
      status: _string(json['status']) ?? 'Menunggu',
      note: _string(json['note']),
      payment: json['payment'] is Map
          ? PaymentModel.fromJson(
              Map<String, dynamic>.from(json['payment'] as Map),
            )
          : null,
      createdAt: _date(json['created_at']),
      expiredAt: _date(
        json['expires_at'] ?? json['expired_at'] ?? json['payment_expires_at'],
      ),
    );
  }
}

class BookingRescheduleModel {
  final int id;
  final int bookingId;
  final String requestedDate;
  final String requestedStartTime;
  final String requestedEndTime;
  final String? note;
  final String status;
  final String? adminNote;
  final DateTime? createdAt;
  final DateTime? processedAt;

  const BookingRescheduleModel({
    required this.id,
    required this.bookingId,
    required this.requestedDate,
    required this.requestedStartTime,
    required this.requestedEndTime,
    this.note,
    required this.status,
    this.adminNote,
    this.createdAt,
    this.processedAt,
  });

  bool get isPending => status.trim().toLowerCase() == 'menunggu';

  factory BookingRescheduleModel.fromJson(Map<String, dynamic> json) {
    return BookingRescheduleModel(
      id: _int(json['id']),
      bookingId: _int(json['booking_id']),
      requestedDate: _string(json['requested_date']) ?? '-',
      requestedStartTime: _string(json['requested_start_time']) ?? '-',
      requestedEndTime: _string(json['requested_end_time']) ?? '-',
      note: _string(json['note']),
      status: _string(json['status']) ?? 'Menunggu',
      adminNote: _string(json['admin_note']),
      createdAt: _date(json['created_at']),
      processedAt: _date(json['processed_at']),
    );
  }
}

class BookingModel {
  final int id;
  final String status;
  final String effectiveStatus;
  final String paymentMethod;
  final String bookingDate;
  final String startTime;
  final String endTime;
  final int hours;
  final int bonusHours;
  final int originalPrice;
  final int discountAmount;
  final int totalPrice;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final CourtModel? court;
  final PaymentModel? payment;
  final bool isPaid;
  final int? openMatchId;
  final bool hasReview;
  final String? paymentProofUrl;
  final List<BookingExtensionModel> extensions;
  final List<BookingRescheduleModel> rescheduleRequests;
  final int? promoId;
  final Map<String, dynamic>? promo;
  final PriceBreakdownModel? priceBreakdown;

  const BookingModel({
    required this.id,
    required this.status,
    required this.effectiveStatus,
    required this.paymentMethod,
    required this.bookingDate,
    required this.startTime,
    required this.endTime,
    required this.hours,
    this.bonusHours = 0,
    this.originalPrice = 0,
    this.discountAmount = 0,
    required this.totalPrice,
    this.createdAt,
    this.expiresAt,
    this.court,
    this.payment,
    this.isPaid = false,
    this.openMatchId,
    this.hasReview = false,
    this.paymentProofUrl,
    this.extensions = const [],
    this.rescheduleRequests = const [],
    this.promoId,
    this.promo,
    this.priceBreakdown,
  });

  String get bookingCode => '#BK${id.toString().padLeft(6, '0')}';

  bool get isCashPayment =>
      const {'cash', 'tunai'}.contains(paymentMethod.toLowerCase());

  /// Batas pembayaran (aturan web): Midtrans 15 menit, Cash 30 menit.
  DateTime? get paymentExpiresAt {
    final base = createdAt;
    if (base != null) {
      if (isCashPayment) return base.add(const Duration(minutes: 30));
      if (paymentMethod.toLowerCase() == 'midtrans') {
        return base.add(const Duration(minutes: 15));
      }
    }
    return expiresAt ?? payment?.expiresAt;
  }

  bool get isWaitingPayment {
    if (isPaid) return false;
    if (bookingStatusKey != 'menunggu_pembayaran') return false;
    final method = paymentMethod.toLowerCase();
    return method == 'midtrans' || method == 'cash' || method == 'tunai';
  }

  String get _rawStatus => effectiveStatus.trim().isNotEmpty
      ? effectiveStatus.toLowerCase().trim()
      : status.toLowerCase().trim();

  /// Normalized booking status key for filters/badges.
  String get bookingStatusKey {
    final value = _rawStatus;
    if (const {
      'dibatalkan',
      'batal',
      'expired',
      'cancelled',
      'canceled',
      'deny',
      'denied',
      'failed',
      'failure',
    }.contains(value)) {
      return 'dibatalkan';
    }
    if (const {'selesai', 'completed', 'complete', 'done'}.contains(value)) {
      return 'selesai';
    }
    if (const {
      'lunas',
      'settlement',
      'capture',
      'success',
      'paid',
    }.contains(value)) {
      return 'lunas';
    }
    if (const {
      'confirmed',
      'dikonfirmasi',
      'disetujui',
      'approved',
      'accept',
      'accepted',
      'booked',
      'aktif',
      'active',
    }.contains(value)) {
      return isPaid ? 'lunas' : 'menunggu_konfirmasi';
    }
    if (const {
      'menunggu_konfirmasi',
      'waiting_confirmation',
      'processing',
      'konfirmasi',
      'menunggu konfirmasi',
    }.contains(value)) {
      return 'menunggu_konfirmasi';
    }
    if (const {
      'dp',
      'down_payment',
      'partial',
      'partially_paid',
    }.contains(value)) {
      return 'menunggu_pembayaran';
    }
    if (const {'menunggu', 'pending', 'unpaid'}.contains(value)) {
      // If it's already paid (e.g. cash waiting confirmation in some flows),
      // treat as waiting confirmation.
      if (isPaid) return 'menunggu_konfirmasi';
      return 'menunggu_pembayaran';
    }
    return value.isEmpty ? 'menunggu_pembayaran' : value;
  }

  bool get isActive {
    return bookingStatusKey == 'menunggu_pembayaran' ||
        bookingStatusKey == 'menunggu_konfirmasi' ||
        bookingStatusKey == 'lunas';
  }

  bool get isCompleted {
    return bookingStatusKey == 'selesai' || bookingStatusKey == 'dibatalkan';
  }

  bool get isCancelled => bookingStatusKey == 'dibatalkan';

  String get courtName =>
      court?.name ?? court?.displayName ?? 'Lapangan ArenaSports';

  String get venueName => court?.venueName ?? 'Venue ArenaSports';

  String get imageUrl => court?.imageUrl ?? '';

  String get venueAddress => court?.venueAddress ?? '';

  /// Semua foto lapangan/venue pada booking ini (foto utama + galeri).
  List<String> get galleryImages {
    final images = <String>[];
    void add(String? value) {
      final text = value?.trim();
      if (text == null || text.isEmpty || images.contains(text)) return;
      images.add(text);
    }

    add(imageUrl);
    for (final image in court?.galleryImages ?? const <String>[]) {
      add(image);
    }
    return images;
  }

  String get dateLabel => bookingDate;

  String get timeLabel => '$startTime - $endTime';

  /// Whether this booking slot/time has already passed (uses end time).
  bool get isPast {
    try {
      final parts = bookingDate.split('-');
      if (parts.length != 3) return false;
      final y = int.parse(parts[0]);
      final m = int.parse(parts[1]);
      final d = int.parse(parts[2]);
      final tParts = endTime.split(':');
      final hh = int.parse(tParts[0]);
      final mm = tParts.length > 1 ? int.parse(tParts[1]) : 0;
      final endDt = DateTime(y, m, d, hh, mm);
      return DateTime.now().isAfter(endDt);
    } catch (_) {
      return false;
    }
  }

  String get bookingStatusLabel {
    switch (bookingStatusKey) {
      case 'menunggu_pembayaran':
        if (const {
          'dp',
          'down_payment',
          'partial',
          'partially_paid',
        }.contains(_rawStatus)) {
          return 'DP Dibayar';
        }
        return 'Menunggu Pembayaran';
      case 'menunggu_konfirmasi':
        return 'Menunggu Konfirmasi';
      case 'lunas':
        return 'Lunas';
      case 'selesai':
        return 'Selesai';
      case 'dibatalkan':
        final value = _rawStatus;
        if (value == 'expired') return 'Kedaluwarsa';
        return 'Dibatalkan';
      default:
        final text = effectiveStatus.trim().isNotEmpty
            ? effectiveStatus.trim()
            : status.trim();
        if (text.isEmpty) return '-';
        return text[0].toUpperCase() + text.substring(1);
    }
  }

  /// Backward-compatible alias.
  String get statusLabel => bookingStatusLabel;

  String get paymentStatusLabel {
    if (payment != null) return payment!.statusLabel;
    if (isPaid) return 'Lunas';
    switch (bookingStatusKey) {
      case 'dibatalkan':
        return _rawStatus == 'expired' ? 'Kedaluwarsa' : 'Dibatalkan';
      case 'menunggu_konfirmasi':
        return 'Menunggu Konfirmasi';
      case 'selesai':
        return 'Lunas';
      case 'lunas':
        return 'Lunas';
      default:
        return 'Menunggu Pembayaran';
    }
  }

  bool get canShowTicket => isPaid;

  bool get canPrintReceipt => isPaid || (payment?.isPaid ?? false);

  bool get canCreateMatch =>
      isPaid && isActive && openMatchId == null && !isCancelled;

  bool get canReview =>
      isPaid &&
      hasEnded &&
      (status.toLowerCase() == 'lunas' ||
          effectiveStatus.toLowerCase() == 'selesai' ||
          bookingStatusKey == 'selesai' ||
          bookingStatusKey == 'lunas') &&
      !hasReview;

  bool get canExtend {
    if (!isPaid || status.toLowerCase() != 'lunas' || !isActive) return false;
    // Perpanjangan hanya untuk booking yang belum mulai.
    final start = _startDateTime();
    if (start == null) return true; // fallback aman jika format tidak dikenali
    return DateTime.now().isBefore(start);
  }

  DateTime? _startDateTime() {
    try {
      final date = bookingDate.trim();
      final time = startTime.trim();
      if (date.isEmpty || date == '-' || time.isEmpty || time == '-') {
        return null;
      }
      final datePart = date.length >= 10 ? date.substring(0, 10) : date;
      final t = time.length >= 5 ? time.substring(0, 5) : time;
      return DateTime.parse('${datePart}T$t:00');
    } catch (_) {
      return null;
    }
  }

  DateTime? _endDateTime() {
    try {
      final date = bookingDate.trim();
      final time = endTime.trim();
      if (date.isEmpty || date == '-' || time.isEmpty || time == '-') {
        return null;
      }
      final datePart = date.length >= 10 ? date.substring(0, 10) : date;
      final t = time.length >= 5 ? time.substring(0, 5) : time;
      return DateTime.parse('${datePart}T$t:00');
    } catch (_) {
      return null;
    }
  }

  bool get hasStarted {
    final start = _startDateTime();
    if (start == null) return false;
    return !DateTime.now().isBefore(start);
  }

  bool get hasEnded {
    final end = _endDateTime();
    if (end == null) return false;
    return !DateTime.now().isBefore(end);
  }

  BookingRescheduleModel? get pendingReschedule {
    if (hasStarted || !isActive || isCancelled) return null;
    for (final request in rescheduleRequests) {
      if (request.isPending) return request;
    }
    return null;
  }

  bool get canReschedule {
    if (!isPaid || status.toLowerCase() != 'lunas' || !isActive) return false;
    if (pendingReschedule != null) return false;
    final start = _startDateTime();
    if (start == null) return false;
    return DateTime.now().isBefore(start);
  }

  bool get hasPromo =>
      promoId != null || promo != null || (discountAmount > 0) || (bonusHours > 0);

  String get promoName {
    final snapshotName = promo?['name']?.toString().trim();
    if (snapshotName != null && snapshotName.isNotEmpty) return snapshotName;
    return 'Promo';
  }

  String get promoLabel {
    final snapshotLabel = promo?['label']?.toString().trim();
    if (snapshotLabel != null && snapshotLabel.isNotEmpty) return snapshotLabel;
    final snapshotValue = promo?['value_label']?.toString().trim();
    if (snapshotValue != null && snapshotValue.isNotEmpty) return snapshotValue;
    return promoName;
  }

  factory BookingModel.fromJson(Map<String, dynamic> json) {
    final breakdownJson = json['price_breakdown'] is Map
        ? Map<String, dynamic>.from(json['price_breakdown'] as Map)
        : null;
    final breakdown = breakdownJson == null ? null : PriceBreakdownModel.fromJson(breakdownJson);
    final original = _int(json['original_price']) != 0
        ? _int(json['original_price'])
        : (breakdown?.originalPrice ?? 0);
    final discount = _int(json['discount_amount']) != 0
        ? _int(json['discount_amount'])
        : (breakdown?.discountAmount ?? 0);
    final bonus = _int(json['bonus_hours']) != 0
        ? _int(json['bonus_hours'])
        : (breakdown?.bonusHours ?? 0);
    return BookingModel(
      id: _int(json['id']),
      status: _string(json['status']) ?? 'Menunggu',
      effectiveStatus:
          _string(json['effective_status']) ??
          _string(json['status']) ??
          'Menunggu',
      paymentMethod: _string(json['payment_method']) ?? 'Cash',
      bookingDate: _string(json['booking_date']) ?? '-',
      startTime: _string(json['start_time']) ?? '-',
      endTime: _string(json['end_time']) ?? '-',
      hours: _int(json['hours']),
      bonusHours: bonus,
      originalPrice: original,
      discountAmount: discount,
      totalPrice: _int(json['total_price']) != 0
          ? _int(json['total_price'])
          : (breakdown?.totalPrice ?? 0),
      createdAt: _date(json['created_at']),
      expiresAt: _date(
        json['expires_at'] ??
            json['expired_at'] ??
            json['payment_expires_at'] ??
            json['expiry_time'] ??
            (json['payment'] is Map
                ? (json['payment'] as Map)['expires_at']
                : null),
      ),
      court: json['court'] is Map
          ? CourtModel.fromJson(Map<String, dynamic>.from(json['court'] as Map))
          : null,
      payment: json['payment'] is Map
          ? PaymentModel.fromJson(
              Map<String, dynamic>.from(json['payment'] as Map),
            )
          : null,
      isPaid: json['is_paid'] == true,
      openMatchId: json['open_match_id'] == null
          ? null
          : _int(json['open_match_id']),
      hasReview: json['has_review'] == true,
      paymentProofUrl:
          _string(json['payment_proof_url']) ??
          _string(json['payment_proof']) ??
          _string(json['proof_url']) ??
          _string(json['bukti_pembayaran']) ??
          (json['payment'] is Map
              ? (_string((json['payment'] as Map)['payment_proof_url']) ??
                    _string((json['payment'] as Map)['payment_proof']) ??
                    _string((json['payment'] as Map)['proof_url']))
              : null),
      extensions: (json['extensions'] as List? ?? [])
          .whereType<Map>()
          .map(
            (item) =>
                BookingExtensionModel.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      rescheduleRequests: (json['reschedule_requests'] as List? ?? [])
          .whereType<Map>()
          .map(
            (item) => BookingRescheduleModel.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(),
      promoId: json['promo_id'] == null ? null : _int(json['promo_id']),
      promo: json['promo'] is Map ? Map<String, dynamic>.from(json['promo'] as Map) : null,
      priceBreakdown: breakdown,
    );
  }
}

int _int(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

String? _string(dynamic value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

DateTime? _date(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString())?.toLocal();
}
