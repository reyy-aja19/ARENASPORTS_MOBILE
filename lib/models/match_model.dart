/// Membersihkan teks dari simbol mojibake/pemisah yang tidak konsisten
/// (misalnya bullet atau dash yang rusak dari data API) menjadi teks ASCII
/// yang rapi.
String cleanDisplayText(String value) {
  if (value.isEmpty) return value;
  var result = value
      .replaceAll('\u00E2\u0080\u00A2', '-')
      .replaceAll('\u00E2\u0080\u0093', '-')
      .replaceAll('\u00E2\u0080\u0094', '-')
      .replaceAll('\u00E2\u0080\u00A6', '...')
      .replaceAll('\u00C2\u00B7', '-')
      .replaceAll('\u2022', '-')
      .replaceAll('\u00B7', '-')
      .replaceAll('\u2013', '-')
      .replaceAll('\u2014', '-')
      .replaceAll('\u2026', '...')
      .replaceAll('\u00A0', ' ')
      .replaceAll('\uFFFD', '');
  result = result.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  return result;
}

class MatchParticipant {
  final int id;
  final String name;
  final String role;
  final bool isHost;
  final String? teamName;
  final int memberCount;

  const MatchParticipant({
    required this.id,
    required this.name,
    required this.role,
    required this.isHost,
    this.teamName,
    this.memberCount = 1,
  });

  factory MatchParticipant.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value, {int fallback = 0}) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? fallback;
    }

    bool parseBool(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final normalized = value?.toString().toLowerCase().trim();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    return MatchParticipant(
      id: parseInt(json['id']),
      name: cleanDisplayText(json['name']?.toString() ?? 'Pemain'),
      role: cleanDisplayText(json['role']?.toString() ?? 'Pemain'),
      isHost: parseBool(json['is_host']),
      teamName: json['team_name'] == null
          ? null
          : cleanDisplayText(json['team_name'].toString()),
      memberCount: parseInt(json['member_count'], fallback: 1),
    );
  }
}

class MatchRegistration {
  final int id;
  final String displayName;
  final String registrationType;
  final String? teamName;
  final int memberCount;
  final String status;
  final bool isMine;

  const MatchRegistration({
    required this.id,
    required this.displayName,
    required this.registrationType,
    this.teamName,
    this.memberCount = 1,
    this.status = '',
    this.isMine = false,
  });

  factory MatchRegistration.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value, {int fallback = 0}) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? fallback;
    }

    bool parseBool(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final normalized = value?.toString().toLowerCase().trim();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    return MatchRegistration(
      id: parseInt(json['id']),
      displayName: cleanDisplayText(
        json['display_name']?.toString() ??
            json['team_name']?.toString() ??
            'Peserta',
      ),
      registrationType: cleanDisplayText(
        json['registration_type']?.toString() ?? 'Individu',
      ),
      teamName: json['team_name'] == null
          ? null
          : cleanDisplayText(json['team_name'].toString()),
      memberCount: parseInt(json['member_count'], fallback: 1),
      status: cleanDisplayText(json['status']?.toString() ?? ''),
      isMine: parseBool(json['is_mine']),
    );
  }
}

class MatchModel {
  final int id;
  final int? bookingId;
  final String title;
  final String jenis;
  final String tanggal;
  final String startTime;
  final String endTime;
  final int jumlahPemain;
  final int jumlahBergabung;
  final String status;
  final String statusLabel;
  final String statusTone;
  final String deskripsi;
  final String eventType;
  final String registrationType;
  final String capacityUnit;
  final int remainingSlots;
  final String organizer;
  final int registrationFee;
  final String prize;
  final int fieldId;
  final String fieldName;
  final String venueName;
  final String venueAddress;
  final double? venueLatitude;
  final double? venueLongitude;
  final String? googleMapsUrl;
  final String? googleMapsEmbedUrl;
  final String contactPhone;
  final String contactWhatsapp;
  final String level;
  final int? biayaPerPemain;
  final bool isFree;
  final int? bookingTotalPrice;
  final int suggestedPricePerPlayer;
  final String? registrationDeadline;
  final bool isRegistered;
  final String? registrationStatus;
  final String? imageUrl;
  final String? coverImageUrl;
  final bool joined;
  final bool isHost;
  final bool isFull;
  final bool chatAvailable;
  final bool hasEnded;
  final List<MatchParticipant> participants;
  final List<MatchRegistration> registrations;

  const MatchModel({
    required this.id,
    this.bookingId,
    required this.title,
    required this.jenis,
    required this.tanggal,
    required this.startTime,
    required this.endTime,
    required this.jumlahPemain,
    required this.jumlahBergabung,
    required this.status,
    this.statusLabel = '',
    this.statusTone = 'open',
    required this.deskripsi,
    this.eventType = 'open_match',
    this.registrationType = 'Individu',
    this.capacityUnit = 'pemain',
    this.remainingSlots = 0,
    this.organizer = 'Pengguna',
    this.registrationFee = 0,
    this.prize = '',
    this.fieldId = 0,
    this.fieldName = '',
    this.venueName = '',
    this.venueAddress = '',
    this.venueLatitude,
    this.venueLongitude,
    this.googleMapsUrl,
    this.googleMapsEmbedUrl,
    this.contactPhone = '',
    this.contactWhatsapp = '',
    this.level = '',
    this.biayaPerPemain,
    this.isFree = true,
    this.bookingTotalPrice,
    this.suggestedPricePerPlayer = 0,
    this.registrationDeadline,
    this.isRegistered = false,
    this.registrationStatus,
    this.imageUrl,
    this.coverImageUrl,
    this.joined = false,
    this.isHost = false,
    this.isFull = false,
    this.chatAvailable = false,
    this.hasEnded = false,
    this.participants = const [],
    this.registrations = const [],
  });

  bool get isTournament => eventType.toLowerCase() == 'tournament';
  bool get isOpenMatch => !isTournament;
  bool get isGroupMatch =>
      registrationType.toLowerCase().contains('kelompok') ||
      registrationType.toLowerCase().contains('tim');
  String get modeLabel => isTournament
      ? registrationType
      : (isGroupMatch ? 'Cari Lawan' : 'Cari Pemain');
  String get capacityLabel => capacityUnit.isNotEmpty
      ? capacityUnit
      : (isGroupMatch ? 'kelompok' : 'pemain');

  /// Poster upload lebih diprioritaskan, fallback ke foto venue/lapangan.
  String? get posterUrl {
    final cover = (coverImageUrl ?? '').trim();
    if (cover.isNotEmpty) return cover;
    final image = (imageUrl ?? '').trim();
    if (image.isNotEmpty) return image;
    return null;
  }

  int get remainingSlotsCount {
    final computed = jumlahPemain - jumlahBergabung;
    if (computed < 0) return 0;
    if (remainingSlots > 0) return remainingSlots;
    return computed;
  }

  bool get isFullByQuota =>
      isFull || (jumlahPemain > 0 && jumlahBergabung >= jumlahPemain);

  bool get isAlmostFullByQuota =>
      !isFullByQuota && remainingSlotsCount > 0 && remainingSlotsCount <= 2;

  DateTime? _combineDate(String date, String time) {
    final dateParts = date.split('-');
    if (dateParts.length != 3) return null;
    final year = int.tryParse(dateParts[0]);
    final month = int.tryParse(dateParts[1]);
    final day = int.tryParse(dateParts[2]);
    if (year == null || month == null || day == null) return null;
    final timeParts = time.split(':');
    final hour = int.tryParse(timeParts.first);
    final minute = timeParts.length > 1 ? int.tryParse(timeParts[1]) : 0;
    if (hour == null || minute == null) return null;
    return DateTime(year, month, day, hour, minute);
  }

  bool hasStartedAt(DateTime now) {
    final start = _combineDate(tanggal, startTime);
    return start != null && !now.isBefore(start);
  }

  bool hasEndedAt(DateTime now) {
    final end = _combineDate(tanggal, endTime.isNotEmpty ? endTime : startTime);
    return end != null && now.isAfter(end);
  }

  /// Status tampilan Open Match mengikuti aturan web: Mencari Pemain,
  /// Hampir Penuh (sisa 1-2 slot), Penuh, Berlangsung, Selesai.
  String displayStatusAt(DateTime now) {
    if (isTournament) {
      if (statusLabel.trim().isNotEmpty) return statusLabel.trim();
      return status.trim().isNotEmpty ? status.trim() : 'Dibuka';
    }
    final rawStatus = status.toLowerCase();
    if (rawStatus.contains('batal')) return 'Dibatalkan';
    if (rawStatus.contains('selesai') || hasEndedAt(now)) return 'Selesai';
    if (hasStartedAt(now)) return 'Berlangsung';
    if (isFullByQuota) return 'Penuh';
    if (isAlmostFullByQuota) return 'Hampir Penuh';
    return 'Mencari Pemain';
  }

  String get displayStatus => displayStatusAt(DateTime.now());

  factory MatchModel.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value, {int fallback = 0}) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? fallback;
    }

    double? parseDouble(dynamic value) {
      if (value == null) return null;
      if (value is num) return value.toDouble();
      return double.tryParse(value.toString());
    }

    bool parseBool(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final normalized = value?.toString().toLowerCase().trim();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    final biaya = json['biaya_per_pemain'];
    final parsedBiaya = biaya == null ? null : parseInt(biaya);
    final participantsRaw = json['participants'];
    final participants = participantsRaw is List
        ? participantsRaw
            .whereType<Map>()
            .map((item) => MatchParticipant.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : const <MatchParticipant>[];
    final registrationsRaw = json['registrations'];
    final registrations = registrationsRaw is List
        ? registrationsRaw
            .whereType<Map>()
            .map((item) => MatchRegistration.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : const <MatchRegistration>[];

    return MatchModel(
      id: parseInt(json['id']),
      bookingId: json['booking_id'] == null ? null : parseInt(json['booking_id']),
      title: cleanDisplayText(json['title']?.toString() ?? 'Open Match'),
      jenis: cleanDisplayText(json['jenis']?.toString() ?? '-'),
      tanggal: json['tanggal']?.toString() ?? '-',
      startTime: json['start_time']?.toString() ?? '-',
      endTime: json['end_time']?.toString() ?? '-',
      jumlahPemain: parseInt(json['jumlah_pemain'] ?? json['capacity']),
      jumlahBergabung: parseInt(json['jumlah_bergabung']),
      status: json['status']?.toString() ?? 'Open',
      statusLabel: json['status_label']?.toString() ?? (json['status']?.toString() ?? 'Open'),
      statusTone: json['status_tone']?.toString() ?? 'open',
      deskripsi: cleanDisplayText(json['deskripsi']?.toString() ?? ''),
      eventType: json['event_type']?.toString() ?? 'open_match',
      registrationType:
          json['registration_type']?.toString() ?? (json['mode']?.toString() ?? 'Individu'),
      capacityUnit: json['capacity_unit']?.toString() ?? 'pemain',
      remainingSlots: parseInt(json['remaining_slots'] ?? json['remaining_quota']),
      organizer: cleanDisplayText(
        json['organizer']?.toString() ?? 'Pengguna',
      ),
      registrationFee: parseInt(json['registration_fee']),
      prize: cleanDisplayText(json['prize']?.toString() ?? ''),
      fieldId: parseInt(json['field_id']),
      fieldName: cleanDisplayText(json['field_name']?.toString() ?? ''),
      venueName: cleanDisplayText(json['venue_name']?.toString() ?? ''),
      venueAddress: cleanDisplayText(
        json['venue_address']?.toString() ?? '',
      ),
      venueLatitude: parseDouble(json['venue_latitude']),
      venueLongitude: parseDouble(json['venue_longitude']),
      googleMapsUrl: json['google_maps_url']?.toString(),
      googleMapsEmbedUrl: json['google_maps_embed_url']?.toString(),
      contactPhone: json['contact_phone']?.toString() ?? '',
      contactWhatsapp: json['contact_whatsapp']?.toString() ?? '',
      level: json['level']?.toString() ?? '',
      biayaPerPemain: parsedBiaya,
      isFree: json['is_free'] == null
          ? (parsedBiaya == null || parsedBiaya <= 0)
          : parseBool(json['is_free']),
      bookingTotalPrice:
          json['booking_total_price'] == null ? null : parseInt(json['booking_total_price']),
      suggestedPricePerPlayer: parseInt(json['suggested_price_per_player']),
      registrationDeadline: json['registration_deadline']?.toString(),
      isRegistered: parseBool(json['is_registered'] ?? json['joined']),
      registrationStatus: json['registration_status']?.toString(),
      imageUrl: json['image_url']?.toString() ?? json['cover_image_url']?.toString(),
      coverImageUrl: json['cover_image_url']?.toString() ?? json['image_url']?.toString(),
      joined: parseBool(json['joined']),
      isHost: parseBool(json['is_host']),
      isFull: parseBool(json['is_full']),
      chatAvailable: parseBool(json['chat_available']),
      hasEnded: parseBool(json['has_ended']),
      participants: participants,
      registrations: registrations,
    );
  }
}
