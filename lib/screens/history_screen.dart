import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/booking_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/match_api.dart';
import '../services/rating_api.dart';
import '../constants/reward_rules.dart';
import '../services/session_service.dart';
import '../utils/booking_receipt_pdf.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_network_image.dart';
import '../widgets/guest_access_overlay.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/scroll_fade_up.dart';
import '../theme/app_theme.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/photo_gallery_screen.dart';
import 'payment_screen.dart';
import 'ticket_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<BookingModel>> _historyFuture;
  bool _isGuest = true;
  bool _isCheckingSession = true;
  bool _isRefreshing = false;
  DateTime? _lastRefreshAt;
  Timer? _statusTicker;
  String _statusFilter = 'semua';
  final Map<int, String> _extendBlockReasonByBookingId = {};
  bool _checkingExtendAvailability = false;


  @override
  void initState() {
    super.initState();
    _historyFuture = Future.value(const <BookingModel>[]);
    _loadSession();

    MatchApi.dataRevision.addListener(_onMatchDataChanged);
    SessionService.authRevision.addListener(_onSessionChanged);

    _statusTicker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || _isGuest) return;
      setState(() {});
    });
  }

  void _onMatchDataChanged() {
    if (!mounted || _isGuest) return;
    _refreshData(force: true);
  }

  void _onSessionChanged() {
    if (!mounted) return;
    _handleSessionChange();
  }

  Future<void> _handleSessionChange() async {
    final loggedIn = await SessionService.isLoggedIn();
    if (!mounted) return;
    if (!loggedIn) {
      setState(() {
        _isGuest = true;
        _isCheckingSession = false;
      });
      return;
    }
    if (_isGuest) {
      setState(() {
        _isGuest = false;
        _isCheckingSession = false;
      });
    }
    _refreshData(force: true);
  }

  @override
  void dispose() {
    MatchApi.dataRevision.removeListener(_onMatchDataChanged);
    SessionService.authRevision.removeListener(_onSessionChanged);
    _statusTicker?.cancel();
    super.dispose();
  }

  Future<void> _loadSession() async {
    final loggedIn = await SessionService.isLoggedIn();
    if (!mounted) return;
    setState(() {
      _isGuest = !loggedIn;
      _isCheckingSession = false;
      if (loggedIn) _historyFuture = ApiService.instance.bookings();
    });
    if (loggedIn) {
      _historyFuture
          .then((bookings) {
            if (mounted) unawaited(_refreshExtendAvailability(bookings));
          })
          .catchError((_) {});
    }
  }

  Future<void> _refreshData({bool force = false}) async {
    if (_isGuest || _isRefreshing) return;
    final now = DateTime.now();
    final last = _lastRefreshAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _isRefreshing = true;
    _lastRefreshAt = now;
    try {
      final future = ApiService.instance.bookings();
      if (mounted) {
        setState(() {
          _historyFuture = future;
        });
      }
      final bookings = await future;
      if (mounted) {
        // Cek ketersediaan perpanjangan di background (tanpa blocking UI).
        unawaited(_refreshExtendAvailability(bookings));
      }
    } catch (_) {
      // Error ditampilkan oleh FutureBuilder. Jangan retry otomatis agar
      // tidak memperparah rate limit.
    } finally {
      _isRefreshing = false;
    }
  }

  Future<void> _refreshExtendAvailability(List<BookingModel> bookings) async {
    if (_checkingExtendAvailability) return;
    final candidates = bookings.where((b) => b.canExtend).toList();
    if (candidates.isEmpty) {
      if (mounted) setState(() => _extendBlockReasonByBookingId.clear());
      return;
    }
    _checkingExtendAvailability = true;
    final next = <int, String>{};
    try {
      for (final booking in candidates) {
        final reason = await _computeExtendBlockReason(booking);
        if (reason != null) next[booking.id] = reason;
      }
    } finally {
      _checkingExtendAvailability = false;
    }
    if (!mounted) return;
    setState(() {
      _extendBlockReasonByBookingId
        ..clear()
        ..addAll(next);
    });
  }

  Future<String?> _computeExtendBlockReason(BookingModel booking) async {
    final courtId = booking.court?.id;
    if (courtId == null || courtId <= 0) return null;

    final endParts = booking.endTime.split(':');
    if (endParts.length < 2) return null;
    final endHour = int.tryParse(endParts[0]);
    final endMinute = int.tryParse(endParts[1]);
    if (endHour == null || endMinute == null) return null;

    try {
      final availability = await ApiService.instance.availability(
        courtId,
        booking.bookingDate,
      );
      final closing = availability.closing.trim();
      final closingParts = closing.split(':');
      final closeHour = closingParts.isNotEmpty
          ? int.tryParse(closingParts[0])
          : null;
      final closeMinute = closingParts.length > 1
          ? int.tryParse(closingParts[1])
          : 0;
      if (closeHour != null && closeMinute != null) {
        final opening = availability.opening.trim();
        final openParts = opening.split(':');
        final openHour = openParts.isNotEmpty ? int.tryParse(openParts[0]) : null;
        final openMinute = openParts.length > 1 ? (int.tryParse(openParts[1]) ?? 0) : 0;
        final openMinutes = (openHour ?? 0) * 60 + openMinute;

        var endMinutes = endHour * 60 + endMinute;
        var closeMinutes = closeHour * 60 + closeMinute;

        // 00:00 = tutup akhir hari (24:00). Jika tutup <= buka, anggap lintas hari.
        if (closeMinutes == 0) {
          closeMinutes = 24 * 60;
        } else if (openHour != null && closeMinutes <= openMinutes) {
          closeMinutes += 24 * 60;
        }

        // Normalisasi end time untuk venue lintas hari (00:00/01:00).
        if (endMinutes == 0 && closeMinutes >= 24 * 60) {
          endMinutes = 24 * 60;
        } else if (openHour != null && closeMinutes > 24 * 60 && endMinutes < openMinutes) {
          endMinutes += 24 * 60;
        }

        if (endMinutes >= closeMinutes) {
          return 'Tidak bisa perpanjang: jam operasional venue sudah tutup (${availability.closing}).';
        }
      }

      final start = DateTime(2000, 1, 1, endHour, endMinute);
      final finish = start.add(const Duration(hours: 1));
      final startLabel =
          '${start.hour.toString().padLeft(2, '0')}:${start.minute.toString().padLeft(2, '0')}';
      final endLabel =
          '${finish.hour.toString().padLeft(2, '0')}:${finish.minute.toString().padLeft(2, '0')}';

      AvailabilitySlot? slot;
      for (final s in availability.slots) {
        if (s.startTime == startLabel) {
          slot = s;
          break;
        }
      }

      if (slot == null) {
        return 'Tidak bisa perpanjang: slot $startLabel-$endLabel di luar jam operasional venue.';
      }
      if (!slot.available) {
        return 'Tidak bisa perpanjang: slot $startLabel-$endLabel sudah dibooking.';
      }
      return null;
    } catch (_) {
      // Jika cek gagal, jangan blokir aksi; validasi tetap dilakukan saat submit.
      return null;
    }
  }

  List<BookingModel> _filteredBookings(List<BookingModel> all) {
    if (_statusFilter == 'semua') return all;
    return all.where((b) {
      final key = b.bookingStatusKey;
      switch (_statusFilter) {
        case 'menunggu':
          return key == 'menunggu_pembayaran' ||
              key == 'menunggu_konfirmasi' ||
              key == 'menunggu' ||
              key == 'pending';
        case 'lunas':
          return key == 'lunas';
        case 'selesai':
          return key == 'selesai';
        case 'dibatalkan':
          return key == 'dibatalkan';
        default:
          return key == _statusFilter;
      }
    }).toList();
  }

  static const List<(String, String)> _bookingFilters = [
    ('semua', 'Semua'),
    ('menunggu', 'Menunggu'),
    ('lunas', 'Lunas'),
    ('selesai', 'Selesai'),
    ('dibatalkan', 'Dibatalkan'),
  ];

  Widget _buildFilterChips() {
    return SizedBox(
      height: 58,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        scrollDirection: Axis.horizontal,
        itemBuilder: (_, i) {
          final f = _bookingFilters[i];
          final selected = _statusFilter == f.$1;
          return AnimatedContainer(
            duration: Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.22),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ]
                  : const [],
            ),
            child: ChoiceChip(
              label: Text(f.$2),
              selected: selected,
              showCheckmark: false,
              onSelected: (_) => setState(() => _statusFilter = f.$1),
              selectedColor: AppColors.primary,
              labelStyle: TextStyle(
                color: selected ? Colors.white : context.appColors.textSecondary,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
              backgroundColor: context.appColors.surface,
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              side: BorderSide(
                color: selected
                    ? AppColors.primary
                    : context.appColors.border,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          );
        },
        separatorBuilder: (_, _) => SizedBox(width: 10),
        itemCount: _bookingFilters.length,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        title: Text(
          'Riwayat Booking',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: context.appColors.surface,
        foregroundColor: context.appColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
      ),
      body: _isCheckingSession
          ? Column(
              children: [
                _buildFilterChips(),
                const Expanded(child: BookingListSkeleton(itemCount: 3)),
              ],
            )
          : GuestAccessOverlay(
              isGuest: _isGuest,
              message: 'Login untuk melihat riwayat booking kamu.',
              child: FutureBuilder<List<BookingModel>>(
                future: _historyFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Column(
                      children: [
                        _buildFilterChips(),
                        const Expanded(
                          child: BookingListSkeleton(itemCount: 3),
                        ),
                      ],
                    );
                  }
                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 44,
                              color: Colors.redAccent,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              error is ApiException
                                  ? error.message
                                  : 'Gagal memuat data: $error',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: context.appColors.textSecondary),
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: () => _refreshData(force: true),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Coba Lagi'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final all = snapshot.data ?? const <BookingModel>[];
                  final filtered = _filteredBookings(all);
                  return Column(
                    children: [
                      _buildFilterChips(),
                      Expanded(
                        child: ArenaRefreshIndicator(
                          onRefresh: () => _refreshData(force: true),
                          child: filtered.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    24,
                                    56,
                                    24,
                                    24,
                                  ),
                                  children: [
                                    _buildEmptyBookingState(
                                      hasAnyBooking: all.isNotEmpty,
                                    ),
                                  ],
                                )
                              : ListView.builder(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    16,
                                    16,
                                    90,
                                  ),
                                  itemCount: filtered.length,
                                  itemBuilder: (context, i) =>
                                      ScrollFadeUp(child: _historyCard(filtered[i])),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
    );
  }

  Widget _statusBadge(String label, String statusKey, {bool compact = false}) {
    final color = _statusColorFromKey(statusKey);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: compact ? 9 : 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Color _statusColorFromKey(String key) {
    switch (key.toLowerCase()) {
      case 'menunggu':
      case 'pending':
        return Colors.orange;
      case 'dp':
        return Colors.amber.shade700;
      case 'lunas':
      case 'settlement':
      case 'capture':
      case 'success':
      case 'paid':
        return AppColors.primary;
      case 'selesai':
      case 'completed':
        return Colors.blueGrey;
      case 'dibatalkan':
      case 'batal':
      case 'expired':
      case 'cancelled':
      case 'deny':
      case 'failed':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  Widget _buildEmptyBookingState({required bool hasAnyBooking}) {
    final title = hasAnyBooking
        ? 'Tidak ada booking di filter ini'
        : 'Belum ada booking';
    final subtitle = hasAnyBooking
        ? 'Coba pilih status lain untuk melihat riwayat booking kamu.'
        : 'Yuk mulai booking lapangan favoritmu dan main bareng teman.';

    return Container(
      padding: EdgeInsets.fromLTRB(20, 28, 20, 24),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.appColors.border),
        boxShadow: [
          BoxShadow(
            color: Color(0xFF0F2D22).withValues(alpha: 0.05),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: context.appColors.lightGreen,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.sports_soccer_rounded,
              color: AppColors.primary,
              size: 44,
            ),
          ),
          SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: context.appColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              height: 1.5,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 20),
          if (!hasAnyBooking)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/home',
                  (route) => false,
                ),
                icon: const Icon(Icons.search_rounded, size: 18),
                label: const Text('Cari Lapangan / Booking Sekarang'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: () => setState(() => _statusFilter = 'semua'),
              icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
              label: const Text('Lihat Semua Booking'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _historyCard(BookingModel booking) {
    final statusKey = booking.bookingStatusKey;
    final statusColor = _statusColorFromKey(statusKey);
    final images = booking.galleryImages;
    final status = statusKey;
    final canPay =
        booking.isActive &&
        booking.paymentMethod.toLowerCase() == 'midtrans' &&
        status == 'menunggu_pembayaran';
    final canCancel =
        booking.isActive &&
        !booking.isCancelled &&
        !booking.hasStarted &&
        const {'menunggu_pembayaran', 'menunggu_konfirmasi'}.contains(status);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appColors.border),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F2D22).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardImage(booking, images, statusColor),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            booking.courtName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: context.appColors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                Icons.storefront_outlined,
                                size: 14,
                                color: context.appColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  booking.venueName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: context.appColors.textSecondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: context.appColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.appColors.border),
                      ),
                      child: Text(
                        booking.bookingCode,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.appColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.appColors.border),
                  ),
                  child: Column(
                    children: [
                      _infoRow(
                        Icons.calendar_month_outlined,
                        'Tanggal',
                        booking.bookingDate,
                      ),
                      _infoRow(
                        Icons.schedule_rounded,
                        'Jam bermain',
                        '${booking.timeLabel} (${booking.hours} jam)',
                      ),
                      if (booking.hasPromo) ...[
                        _infoRow(
                          Icons.local_offer_outlined,
                          'Promo',
                          booking.promoLabel,
                        ),
                        if (booking.discountAmount > 0)
                          _infoRow(
                            Icons.discount_outlined,
                            'Diskon',
                            '-Rp ${booking.discountAmount}',
                          ),
                        if (booking.bonusHours > 0)
                          _infoRow(
                            Icons.add_alarm_outlined,
                            'Bonus jam',
                            'Gratis +${booking.bonusHours} jam',
                          ),
                      ],
                      _infoRow(
                        Icons.payments_outlined,
                        'Total pembayaran',
                        'Rp ${booking.totalPrice}',
                      ),
                      _infoRow(
                        Icons.credit_card_outlined,
                        'Metode pembayaran',
                        booking.paymentMethod,
                      ),
                      _infoRowStatus(
                        'Status booking',
                        booking.bookingStatusLabel,
                        booking.bookingStatusKey,
                      ),
                      _infoRowStatus(
                        'Status pembayaran',
                        booking.paymentStatusLabel,
                        _paymentStatusKey(booking),
                        isLast: true,
                      ),
                    ],
                  ),
                ),
                if (booking.extensions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.isDark
                          ? const Color(0xFF2B2110)
                          : const Color(0xFFFFF8ED),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: context.isDark
                            ? const Color(0xFF5C4218)
                            : const Color(0xFFFDE7C2),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.more_time_rounded,
                          size: 16,
                          color: context.isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFD97706),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _formatExtensionSummary(booking),
                            softWrap: true,
                            style: TextStyle(
                              fontSize: 11,
                              color: context.isDark
                                  ? const Color(0xFFFDE68A)
                                  : const Color(0xFF92400E),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (booking.isWaitingPayment &&
                    booking.paymentExpiresAt != null) ...[
                  const SizedBox(height: 10),
                  _PaymentCountdown(
                    expiresAt: booking.paymentExpiresAt!,
                    isCash: booking.isCashPayment,
                    onExpired: () => Future<void>.delayed(const Duration(seconds: 2), () {
                      if (mounted) _refreshData(force: true);
                    }),
                  ),
                ],
                if (_pendingExtension(booking) case final pending?)
                  if (pending.paymentExpiresAt case final expiresAt?) ...[
                    const SizedBox(height: 10),
                    _PaymentCountdown(
                      expiresAt: expiresAt,
                      isCash: pending.isCash,
                      onExpired: () => Future<void>.delayed(const Duration(seconds: 2), () {
                        if (mounted) _refreshData(force: true);
                      }),
                    ),
                  ],
                const SizedBox(height: 14),
                _buildActions(booking, canPay: canPay, canCancel: canCancel),
              ],
            ),
          ),
        ],
      ),
    );
  }

  BookingExtensionModel? _pendingExtension(BookingModel booking) {
    for (final extension in booking.extensions) {
      if (extension.isWaitingPayment) return extension;
    }
    return null;
  }

  String _formatExtensionSummary(BookingModel booking) {
    final extensions = booking.extensions;
    if (extensions.isEmpty) return 'Perpanjangan: -';

    // Kelompokkan total jam berdasarkan status (case-insensitive) agar tidak berulang.
    final groupedHours = <String, int>{};
    final displayLabel = <String, String>{};
    for (final e in extensions) {
      final raw = e.status.trim();
      final key = raw.toLowerCase();
      groupedHours[key] = (groupedHours[key] ?? 0) + e.hours;
      displayLabel[key] = raw.isEmpty ? 'Menunggu' : raw;
    }

    if (groupedHours.length == 1) {
      final key = groupedHours.keys.first;
      final totalHours = groupedHours[key] ?? 0;
      final label = displayLabel[key] ?? 'Lunas';
      return 'Perpanjangan: Total $totalHours jam ($label)';
    }

    final parts = groupedHours.entries
        .map((entry) {
          final label = displayLabel[entry.key] ?? entry.key;
          return '${entry.value} jam ($label)';
        })
        .join(', ');
    return 'Perpanjangan: $parts';
  }

  String _paymentStatusKey(BookingModel booking) {
    final s = booking.paymentStatusLabel.toLowerCase();
    if (s.contains('lunas')) return 'lunas';
    if (s.contains('konfirmasi')) return 'menunggu_konfirmasi';
    if (s.contains('menunggu')) return 'menunggu_pembayaran';
    if (s.contains('kedaluwarsa') ||
        s.contains('batal') ||
        s.contains('gagal')) {
      return 'dibatalkan';
    }
    return booking.bookingStatusKey;
  }

  Widget _buildCardImage(
    BookingModel booking,
    List<String> images,
    Color statusColor,
  ) {
    final imageUrl = images.isNotEmpty ? images.first : booking.imageUrl;
    return GestureDetector(
      onTap: images.isNotEmpty
          ? () => _openBookingGallery(booking, images)
          : null,
      child: AspectRatio(
        aspectRatio: 16 / 8.5,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AppNetworkImage(
              imageUrl.isNotEmpty ? imageUrl : null,
              fit: BoxFit.cover,
              fallbackIcon: Icons.sports_soccer_rounded,
              fallbackIconColor: context.appColors.textSecondary,
              backgroundColor: context.appColors.surfaceMuted,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.08),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.45),
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              child: _statusBadge(
                booking.bookingStatusLabel,
                booking.bookingStatusKey,
              ),
            ),
            if (images.length > 1)
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.photo_library_outlined,
                        size: 12,
                        color: context.appColors.surface,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${images.length} foto',
                        style: TextStyle(
                          color: context.appColors.surface,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      booking.venueName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.appColors.surface,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        shadows: [Shadow(blurRadius: 8, color: Colors.black45)],
                      ),
                    ),
                  ),
                  if (images.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.fullscreen_rounded,
                            size: 14,
                            color: AppColors.primary,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Lihat foto',
                            style: TextStyle(
                              color: AppColors.primary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(
    IconData icon,
    String label,
    String value, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF7A8A91)),
          const SizedBox(width: 10),
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.appColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRowStatus(
    String label,
    String value,
    String statusKey, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: context.appColors.textSecondary,
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: _statusBadge(value, statusKey, compact: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(
    BookingModel booking, {
    required bool canPay,
    required bool canCancel,
  }) {
    final hasReview = booking.hasReview;
    final showTicket = booking.canShowTicket;
    final showReceipt = booking.canPrintReceipt;
    final extendBlockReason = _extendBlockReasonByBookingId[booking.id];
    final showExtend = booking.canExtend;
    final extendBlocked = showExtend && extendBlockReason != null;
    final showRate = booking.canReview;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canPay) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _continuePayment(booking),
              icon: const Icon(Icons.credit_card_rounded, size: 18),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              label: const Text(
                'LANJUTKAN PEMBAYARAN',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _showBookingDetail(booking),
                icon: const Icon(Icons.info_outline_rounded, size: 18),
                style: _outlineStyle(context.appColors.textPrimary),
                label: const Text('Lihat Detail'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: showTicket ? () => _openTicket(booking) : null,
                icon: const Icon(Icons.confirmation_number_outlined, size: 18),
                style: _outlineStyle(AppColors.primary),
                label: const Text('Lihat Tiket'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: showReceipt ? () => _printReceipt(booking) : null,
                icon: const Icon(Icons.print_outlined, size: 18),
                style: _outlineStyle(context.appColors.textSecondary),
                label: const Text('Cetak Struk'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: showExtend
                  ? OutlinedButton.icon(
                      onPressed: extendBlocked
                          ? () => _showExtendBlockedMessage(extendBlockReason)
                          : () => _requestExtension(booking),
                      icon: const Icon(Icons.more_time_rounded, size: 18),
                      style: _outlineStyle(
                        extendBlocked
                            ? const Color(0xFF8A9690)
                            : const Color(0xFF2563EB),
                      ),
                      label: Text(extendBlocked ? 'Tidak Bisa' : 'Perpanjang'),
                    )
                  : showRate
                  ? OutlinedButton.icon(
                      onPressed: () => _submitReview(booking),
                      icon: const Icon(Icons.star_outline_rounded, size: 18),
                      style: _outlineStyle(const Color(0xFFF59E0B)),
                      label: const Text('Beri Rating'),
                    )
                  : OutlinedButton.icon(
                      onPressed: null,
                      icon: Icon(
                        hasReview
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: 18,
                      ),
                      style: _outlineStyle(const Color(0xFFF59E0B)),
                      label: Text(hasReview ? 'Sudah Dirating' : 'Beri Rating'),
                    ),
            ),
          ],
        ),
        if (booking.pendingReschedule case final pending?) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.appColors.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.appColors.border),
            ),
            child: Text(
              'Reschedule menunggu persetujuan admin venue -> ${pending.requestedDate} - ${pending.requestedStartTime}-${pending.requestedEndTime}',
              style: TextStyle(
                fontSize: 11.5,
                color: context.appColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ] else if (booking.rescheduleRequests.cast<BookingRescheduleModel?>().firstWhere(
              (r) {
                final s = (r?.status ?? '').trim().toLowerCase();
                return s == 'ditolak' || s == 'rejected';
              },
              orElse: () => null,
            ) case final rejected?) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.isDark ? const Color(0xFF3A1A1D) : const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.isDark ? const Color(0xFF7F2A34) : const Color(0xFFFECACA)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reschedule Ditolak',
                  style: TextStyle(fontSize: 11.5, color: context.isDark ? const Color(0xFFFDA4AF) : const Color(0xFFBE123C), fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Jadwal yang diajukan:  • -',
                  style: TextStyle(fontSize: 11, color: context.appColors.textSecondary, fontWeight: FontWeight.w600),
                ),
                if ((rejected.adminNote ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Alasan: ',
                    style: TextStyle(fontSize: 11, color: context.isDark ? const Color(0xFFFECACA) : const Color(0xFF9F1239), height: 1.35),
                  ),
                ],
              ],
            ),
          ),
        ] else if (booking.canReschedule) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _requestReschedule(booking),
              icon: const Icon(Icons.calendar_month_rounded, size: 18),
              style: _outlineStyle(const Color(0xFF0F766E)),
              label: const Text('Reschedule Booking'),
            ),
          ),
        ],
        if (extendBlocked) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.isDark
                  ? const Color(0xFF33181B)
                  : const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: context.isDark
                    ? const Color(0xFF6B282E)
                    : const Color(0xFFFECACA),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: context.isDark
                      ? const Color(0xFFF87171)
                      : const Color(0xFFDC2626),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    extendBlockReason,
                    style: TextStyle(
                      fontSize: 11,
                      color: context.isDark
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFB91C1C),
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (canCancel) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _cancelPayment(booking),
              icon: const Icon(
                Icons.cancel_outlined,
                size: 18,
                color: Colors.redAccent,
              ),
              label: const Text(
                'Batalkan Booking',
                style: TextStyle(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
        if (!showTicket && !showReceipt)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Tiket dan struk tersedia setelah pembayaran dikonfirmasi.',
              style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
            ),
          ),
      ],
    );
  }

  ButtonStyle _outlineStyle(Color color) {
    return OutlinedButton.styleFrom(
      foregroundColor: color,
      disabledForegroundColor: context.appColors.textSecondary,
      side: BorderSide(color: color.withValues(alpha: 0.45)),
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
    );
  }

  void _showExtendBlockedMessage(String message) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Perpanjangan Tidak Tersedia'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  void _openTicket(BookingModel booking) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TicketScreen(bookingId: booking.id)),
    );
  }

  void _showBookingDetail(BookingModel booking) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        final images = booking.galleryImages;
        final canPay =
            booking.isActive &&
            booking.paymentMethod.toLowerCase() == 'midtrans' &&
            booking.bookingStatusKey == 'menunggu_pembayaran';
        return SafeArea(
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.82,
            minChildSize: 0.5,
            maxChildSize: 0.95,
            builder: (_, controller) => ListView(
              controller: controller,
              padding: EdgeInsets.fromLTRB(20, 10, 20, 24),
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.appColors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Detail Booking',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: context.appColors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                if (images.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: AppNetworkImage(
                        images.first,
                        fit: BoxFit.cover,
                        fallbackIcon: Icons.sports_soccer_rounded,
                      ),
                    ),
                  ),
                  SizedBox(height: 14),
                ],
                Text(
                  booking.courtName,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: context.appColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  booking.venueName,
                  style: TextStyle(color: context.appColors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _statusBadge(
                      booking.bookingStatusLabel,
                      booking.bookingStatusKey,
                    ),
                    _statusBadge(
                      'Pembayaran: ${booking.paymentStatusLabel}',
                      _paymentStatusKey(booking),
                    ),
                  ],
                ),
                if (booking.isWaitingPayment &&
                    booking.paymentExpiresAt != null) ...[
                  const SizedBox(height: 12),
                  _PaymentCountdown(
                    expiresAt: booking.paymentExpiresAt!,
                    isCash: booking.isCashPayment,
                  ),
                ],
                const SizedBox(height: 16),
                _detailTile('Kode booking', booking.bookingCode),
                _detailTile('Tanggal booking', booking.bookingDate),
                _detailTile('Jam bermain', booking.timeLabel),
                _detailTile('Durasi', '${booking.hours} jam'),
                if (booking.hasPromo) _detailTile('Promo', booking.promoLabel),
                if (booking.originalPrice > 0 && booking.discountAmount > 0)
                  _detailTile('Harga normal', 'Rp ${booking.originalPrice}'),
                if (booking.discountAmount > 0)
                  _detailTile('Diskon promo', '-Rp ${booking.discountAmount}'),
                if (booking.bonusHours > 0)
                  _detailTile('Bonus jam', 'Gratis +${booking.bonusHours} jam'),
                _detailTile('Total pembayaran', 'Rp ${booking.totalPrice}'),
                _detailTile('Metode pembayaran', booking.paymentMethod),
                _detailTile('Status booking', booking.bookingStatusLabel),
                _detailTile('Status pembayaran', booking.paymentStatusLabel),
                if (booking.venueAddress.isNotEmpty)
                  _detailTile('Alamat venue', booking.venueAddress),
                if (booking.payment?.transactionId != null &&
                    booking.payment!.transactionId!.isNotEmpty)
                  _detailTile('ID Transaksi', booking.payment!.transactionId!),
                if (booking.extensions.isNotEmpty) ...[
                  SizedBox(height: 10),
                  Text(
                    'Riwayat Perpanjangan',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  SizedBox(height: 8),
                  ...booking.extensions.map(
                    (e) => Container(
                      margin: EdgeInsets.only(bottom: 8),
                      padding: EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.appColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.appColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Durasi: ${e.hours} jam\nWaktu: ${e.previousEndTime} - ${e.newEndTime}\nBiaya: Rp ${e.amount}\nStatus: ${e.status}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (e.isWaitingPayment)
                            if (e.paymentExpiresAt case final expiresAt?) ...[
                              const SizedBox(height: 8),
                              _PaymentCountdown(
                                expiresAt: expiresAt,
                                isCash: e.isCash,
                              ),
                            ],
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'Aksi',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                const SizedBox(height: 10),
                if (canPay)
                  _detailAction(
                    icon: Icons.credit_card_rounded,
                    label: 'Lanjutkan Pembayaran',
                    color: const Color(0xFF2563EB),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _continuePayment(booking);
                    },
                  ),
                _detailAction(
                  icon: Icons.confirmation_number_outlined,
                  label: 'Lihat Tiket (bukti check-in)',
                  color: AppColors.primary,
                  enabled: booking.canShowTicket,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openTicket(booking);
                  },
                ),
                _detailAction(
                  icon: Icons.print_outlined,
                  label: 'Cetak Struk',
                  color: context.appColors.textSecondary,
                  enabled: booking.canPrintReceipt,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _printReceipt(booking);
                  },
                ),
                if ((booking.paymentProofUrl ?? '').isNotEmpty)
                  _detailAction(
                    icon: Icons.receipt_long_outlined,
                    label: 'Lihat Bukti Pembayaran',
                    color: const Color(0xFF1D4ED8),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _showPaymentProof(booking.paymentProofUrl!);
                    },
                  ),
                _detailAction(
                  icon: Icons.calendar_month_rounded,
                  label: booking.pendingReschedule != null
                      ? 'Reschedule (Menunggu Persetujuan)'
                      : 'Reschedule Booking',
                  color: const Color(0xFF0F766E),
                  enabled: booking.canReschedule,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _requestReschedule(booking);
                  },
                ),
                _detailAction(
                  icon: Icons.more_time_rounded,
                  label:
                      (_extendBlockReasonByBookingId[booking.id] != null &&
                          booking.canExtend)
                      ? 'Perpanjang Durasi (Tidak Tersedia)'
                      : 'Perpanjang Durasi',
                  color: const Color(0xFF2563EB),
                  enabled: booking.canExtend,
                  onTap: () {
                    final reason = _extendBlockReasonByBookingId[booking.id];
                    Navigator.pop(sheetContext);
                    if (reason != null && booking.canExtend) {
                      _showExtendBlockedMessage(reason);
                      return;
                    }
                    _requestExtension(booking);
                  },
                ),
                if (_extendBlockReasonByBookingId[booking.id] != null &&
                    booking.canExtend)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _extendBlockReasonByBookingId[booking.id]!,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFB91C1C),
                        height: 1.35,
                      ),
                    ),
                  ),
                _detailAction(
                  icon: Icons.star_outline_rounded,
                  label: booking.hasReview
                      ? 'Sudah Diberi Rating'
                      : 'Beri Rating',
                  color: const Color(0xFFF59E0B),
                  enabled: booking.canReview,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _submitReview(booking);
                  },
                ),
                const SizedBox(height: 6),
                Text(
                  'Tiket adalah bukti hak penggunaan lapangan untuk check-in. Struk adalah bukti transaksi pembayaran.',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.appColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _detailTile(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.appColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailAction({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: enabled ? onTap : null,
          icon: Icon(icon, size: 18),
          style: OutlinedButton.styleFrom(
            foregroundColor: color,
            disabledForegroundColor: context.appColors.textSecondary,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            side: BorderSide(color: color.withValues(alpha: 0.35)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          label: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  void _openBookingGallery(
    BookingModel booking,
    List<String> images, {
    int initialIndex = 0,
  }) {
    PhotoGalleryScreen.open(
      context,
      images: images,
      initialIndex: initialIndex,
      title: booking.venueName,
    );
  }

  Future<void> _continuePayment(BookingModel booking) async {
    try {
      final snap = await ApiService.instance.checkoutBooking(booking.id);
      if (!mounted) return;
      if (snap.redirectUrl.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Link pembayaran tidak tersedia. Silakan coba lagi.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      final paid = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => PaymentScreen(
            paymentId: snap.paymentId,
            paymentUrl: snap.redirectUrl,
            orderId: snap.orderId,
            totalPrice: booking.totalPrice.toDouble(),
            venueName: booking.courtName,
            date: booking.bookingDate,
            time: booking.timeLabel,
          ),
        ),
      );
      if (paid == true && mounted) {
        _refreshData(force: true);
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PaymentSuccessScreen(
              venueName: booking.courtName,
              date: booking.bookingDate,
              time: booking.timeLabel,
              totalPrice: booking.totalPrice.toDouble(),
            ),
          ),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _printReceipt(BookingModel booking) async {
    try {
      final user = await SessionService.currentUser();
      final name = (user?['name'] ?? user?['full_name'] ?? '').toString();
      if (!mounted) return;
      await BookingReceiptPdf.showOptions(context, booking, customerName: name);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal membuat bukti pembayaran: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showPaymentProof(String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Bukti Pembayaran',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: AppNetworkImage(
                  url,
                  fit: BoxFit.contain,
                  fallbackIcon: Icons.receipt_long_outlined,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Future<void> _cancelPayment(BookingModel booking) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Batalkan Booking'),
        content: Text(
          'Batalkan booking ini? Status booking akan menjadi Dibatalkan.',
          style: TextStyle(color: context.appColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Tidak'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Batalkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ApiService.instance.cancelBooking(booking.id);
      if (!mounted) return;
      _refreshData(force: true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking ${booking.bookingCode} dibatalkan.'),
          backgroundColor: Colors.orange,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _requestExtension(BookingModel booking) async {
    List<Map<String, dynamic>> playtimeVouchers = const [];
    try {
      final rewards = await ApiService.instance.rewards();
      playtimeVouchers = rewards.redemptions.where((r) {
        final type = (r['reward_type'] ?? r['reward']?['type'] ?? '')
            .toString();
        final used = r['is_used'] == true || r['used_at'] != null;
        final expired =
            r['is_expired'] == true ||
            (r['status'] ?? '').toString().toLowerCase() == 'kedaluwarsa';
        final canUse = r['can_use'] == true;
        final venueId = (r['venue_id'] as num?)?.toInt();
        final bookingVenueId = booking.court?.venueId;
        final venueOk =
            venueId == null ||
            venueId == 0 ||
            bookingVenueId == null ||
            venueId == bookingVenueId;
        return type == 'playtime_voucher' &&
            !used &&
            !expired &&
            canUse &&
            venueOk;
      }).toList();
    } catch (_) {}

    if (!mounted) return;

    int selectedHours = 1;
    int? selectedVoucherId;
    String selectedPaymentMethod = 'Midtrans';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Map<String, dynamic>? selectedVoucher;
          for (final v in playtimeVouchers) {
            if ((v['id'] as num?)?.toInt() == selectedVoucherId) {
              selectedVoucher = v;
              break;
            }
          }
          final freeHours = (selectedVoucher?['free_hours'] as num?)?.toInt();
          final effectiveHours = freeHours ?? selectedHours;
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                Icon(Icons.more_time_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Perpanjang Durasi',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.appColors.background,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          booking.courtName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: context.appColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '${booking.bookingDate} - ${booking.timeLabel}',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.appColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 14),
                  Text(
                    'Voucher Jam Bermain (opsional)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.appColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 8),
                  if (playtimeVouchers.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.appColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.appColors.border),
                      ),
                      child: Text(
                        'Belum ada voucher jam bermain yang bisa dipakai untuk venue ini.',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.appColors.textSecondary,
                        ),
                      ),
                    )
                  else
                    Column(
                      children: [
                        _buildExtensionVoucherCard(
                          title: 'Tanpa voucher',
                          subtitle: 'Bayar sesuai durasi tambahan',
                          icon: Icons.money_off_rounded,
                          selected: selectedVoucherId == null,
                          onTap: () => setDialogState(() {
                            selectedVoucherId = null;
                          }),
                        ),
                        ...playtimeVouchers.map((v) {
                          final id = (v['id'] as num?)?.toInt();
                          final title = (v['reward_title'] ?? 'Voucher')
                              .toString();
                          final hours = (v['free_hours'] as num?)?.toInt() ?? 1;
                          final image = (v['image_url'] ??
                                  v['reward']?['image_url'] ??
                                  '')
                              .toString();
                          return _buildExtensionVoucherCard(
                            title: title,
                            subtitle: 'Gratis +$hours jam bermain',
                            imageUrl: image,
                            icon: Icons.confirmation_number_outlined,
                            selected: selectedVoucherId == id,
                            onTap: () => setDialogState(() {
                              selectedVoucherId = id;
                              selectedHours = hours;
                            }),
                          );
                        }),
                      ],
                    ),
                  SizedBox(height: 14),
                  Text(
                    'Pilih tambahan durasi',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.appColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _hourAdjustButton(
                        icon: Icons.remove_rounded,
                        enabled: selectedVoucherId == null && selectedHours > 1,
                        onTap: () => setDialogState(() => selectedHours--),
                      ),
                      Container(
                        margin: EdgeInsets.symmetric(horizontal: 20),
                        padding: EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: context.appColors.lightGreen,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '$effectiveHours Jam',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      _hourAdjustButton(
                        icon: Icons.add_rounded,
                        enabled: selectedVoucherId == null && selectedHours < 8,
                        onTap: () => setDialogState(() => selectedHours++),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Center(
                    child: Text(
                      selectedVoucherId == null
                          ? 'Maksimal 8 jam'
                          : 'Durasi mengikuti voucher',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  ),
                  if (selectedVoucherId == null) ...[
                    SizedBox(height: 16),
                    Text(
                      'Metode Pembayaran',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.appColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _buildPaymentMethodOption(
                            title: 'Midtrans',
                            subtitle: 'Bayar online',
                            icon: Icons.credit_card_rounded,
                            selected: selectedPaymentMethod == 'Midtrans',
                            onTap: () => setDialogState(
                              () => selectedPaymentMethod = 'Midtrans',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildPaymentMethodOption(
                            title: 'Tunai',
                            subtitle: 'Bayar di venue',
                            icon: Icons.payments_outlined,
                            selected: selectedPaymentMethod == 'Tunai',
                            onTap: () => setDialogState(
                              () => selectedPaymentMethod = 'Tunai',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text(
                  'Batal',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, {
                  'hours': effectiveHours,
                  'voucherId': selectedVoucherId,
                  'paymentMethod': selectedPaymentMethod,
                }),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
                child: Text(
                  selectedVoucherId == null
                      ? 'Ajukan Perpanjangan'
                      : 'Pakai Voucher',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (result == null) return;
    final hours = (result['hours'] as num?)?.toInt() ?? 0;
    final playtimeVoucherId = (result['voucherId'] as num?)?.toInt();
    final paymentMethod =
        (result['paymentMethod'] ?? 'Midtrans').toString();
    if (hours < 1) return;

    try {
      final availabilityIssue = await _extensionAvailabilityIssue(
        booking,
        hours,
      );
      if (!mounted) return;
      if (availabilityIssue != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(availabilityIssue),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      final created = await ApiService.instance.requestExtension(
        booking.id,
        hours: hours,
        playtimeVoucherId: playtimeVoucherId,
        paymentMethod: playtimeVoucherId == null ? paymentMethod : null,
      );
      if (!mounted) return;
      final extension = created.extension;

      final extensionMethod =
          (extension.paymentMethod.trim().isNotEmpty
                  ? extension.paymentMethod
                  : paymentMethod)
              .toLowerCase()
              .trim();
      final isCashExtension = created.requiresAdminConfirmation ||
          extensionMethod == 'cash' ||
          extensionMethod == 'tunai';

      if (isCashExtension) {
        _refreshData(force: true);
        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PaymentSuccessScreen(
              venueName: booking.courtName,
              date: booking.bookingDate,
              time: '${extension.previousEndTime} - ${extension.newEndTime}',
              totalPrice: extension.amount.toDouble(),
              isPendingConfirmation: true,
              title: 'Pengajuan Perpanjangan Terkirim',
              message:
                  'Pengajuan perpanjangan +${extension.hours} jam berhasil dikirim.\nSilakan bayar tunai di venue dan tunggu konfirmasi admin venue.',
              primaryButtonLabel: 'Kembali ke Riwayat Booking',
            ),
          ),
        );
        if (mounted) _refreshData(force: true);
        return;
      }

      if (!created.requiresPayment || extensionMethod == 'voucher') {
        _refreshData(force: true);
        try {
          await ApiService.instance.profile();
        } catch (_) {
          SessionService.dataRevision.value++;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Perpanjangan berhasil dikonfirmasi. +${RewardRules.kBookingRewardPoints} Poin ditambahkan ke akun Anda.',
            ),
            backgroundColor: AppColors.primary,
          ),
        );
        return;
      }

      // Midtrans hanya untuk metode online (bukan cash/voucher).
      if (extensionMethod != 'midtrans') {
        _refreshData(force: true);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Perpanjangan berhasil dibuat. Cek status pembayaran di riwayat booking.',
            ),
            backgroundColor: AppColors.primary,
          ),
        );
        return;
      }

      final snap = await ApiService.instance.checkoutExtension(extension.id);
      if (!mounted) return;
      if (snap.redirectUrl.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Link pembayaran perpanjangan tidak tersedia. Silakan coba lagi.',
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      final paid = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => PaymentScreen(
            paymentId: snap.paymentId,
            paymentUrl: snap.redirectUrl,
            orderId: snap.orderId,
            totalPrice: extension.amount.toDouble(),
            venueName: booking.courtName,
            date: booking.bookingDate,
            time: '${extension.previousEndTime} - ${extension.newEndTime}',
          ),
        ),
      );
      if (paid == true && mounted) {
        _refreshData(force: true);
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PaymentSuccessScreen(
              venueName: booking.courtName,
              date: booking.bookingDate,
              time: '${extension.previousEndTime} - ${extension.newEndTime}',
              totalPrice: extension.amount.toDouble(),
            ),
          ),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    }
  }

  Widget _buildExtensionVoucherCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
    String? imageUrl,
  }) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? colors.lightGreen : colors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.primary : colors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 46,
                  height: 46,
                  color: colors.surfaceMuted,
                  child: (imageUrl ?? '').trim().isNotEmpty
                      ? AppNetworkImage(
                          imageUrl,
                          width: 46,
                          height: 46,
                          fit: BoxFit.cover,
                          errorWidget: Icon(icon, color: AppColors.primary),
                        )
                      : Icon(icon, color: AppColors.primary, size: 22),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? AppColors.primary : colors.textSecondary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentMethodOption({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? colors.lightGreen : colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : colors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.primary),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(fontSize: 10, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _requestReschedule(BookingModel booking) async {
    if (!booking.canReschedule) {
      final pending = booking.pendingReschedule;
      final message = pending != null
          ? 'Masih ada pengajuan reschedule yang menunggu persetujuan admin venue.'
          : 'Reschedule hanya tersedia untuk booking Lunas yang belum dimulai.';
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red),
      );
      return;
    }

    DateTime selectedDate = DateTime.now();
    TimeOfDay selectedStart = _parseTimeOfDay(booking.startTime);
    String note = '';
    String? errorText;
    bool submitting = false;

    final submit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          String two(int v) => v.toString().padLeft(2, '0');
          final startLabel =
              '${two(selectedStart.hour)}:${two(selectedStart.minute)}';
          final endTotal =
              selectedStart.hour * 60 + selectedStart.minute + booking.hours * 60;
          final endLabel =
              '${two((endTotal ~/ 60) % 24)}:${two(endTotal % 60)}';
          final colors = context.appColors;
          final dateLabel = '${selectedDate.year}-${two(selectedDate.month)}-${two(selectedDate.day)}';

          Widget pickerCard({
            required IconData icon,
            required String label,
            required String value,
            required VoidCallback? onTap,
          }) {
            return Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(12),
                child: Ink(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, color: AppColors.primary, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: TextStyle(fontSize: 11, color: colors.textSecondary, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(value, style: TextStyle(fontSize: 14, color: colors.textPrimary, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
                    ],
                  ),
                ),
              ),
            );
          }

          return AlertDialog(
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colors.border),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
            contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            title: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.calendar_month_rounded, color: AppColors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Reschedule Booking',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: colors.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Pilih tanggal dan jam baru dengan durasi yang sama (${booking.hours} jam).',
                        style: TextStyle(fontSize: 12, color: colors.textSecondary, height: 1.35),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: submitting ? null : () => Navigator.pop(dialogContext, false),
                  icon: Icon(Icons.close_rounded, color: colors.textSecondary),
                  tooltip: 'Tutup',
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Jadwal Saat Ini', style: TextStyle(fontSize: 11, color: colors.textSecondary, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 6),
                              Text(
                                '${booking.bookingDate} • ${booking.timeLabel}',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: colors.textPrimary),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${booking.hours} jam',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  pickerCard(
                    icon: Icons.event_rounded,
                    label: 'Tanggal Baru',
                    value: dateLabel,
                    onTap: submitting
                        ? null
                        : () async {
                            final picked = await showDatePicker(
                              context: dialogContext,
                              initialDate: selectedDate,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (picked != null) {
                              setDialogState(() {
                                selectedDate = picked;
                                errorText = null;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 10),
                  pickerCard(
                    icon: Icons.schedule_rounded,
                    label: 'Jam Mulai',
                    value: '$startLabel - $endLabel',
                    onTap: submitting
                        ? null
                        : () async {
                            final picked = await showTimePicker(
                              context: dialogContext,
                              initialTime: selectedStart,
                            );
                            if (picked != null) {
                              setDialogState(() {
                                selectedStart = picked;
                                errorText = null;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    enabled: !submitting,
                    maxLength: 1000,
                    maxLines: 3,
                    onChanged: (value) => note = value,
                    decoration: InputDecoration(
                      labelText: 'Catatan (opsional)',
                      hintText: 'Contoh: ada keperluan mendadak',
                      alignLabelWithHint: true,
                      filled: true,
                      fillColor: colors.surface,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
                      ),
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: const TextStyle(fontSize: 12, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: submitting ? null : () => Navigator.pop(dialogContext, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textPrimary,
                        side: BorderSide(color: colors.border),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: submitting
                          ? null
                          : () async {
                              final nowWib = DateTime.now().toUtc().add(const Duration(hours: 7));
                              final todayWib = DateTime(nowWib.year, nowWib.month, nowWib.day);
                              final dateOnly = DateTime(
                                selectedDate.year,
                                selectedDate.month,
                                selectedDate.day,
                              );
                              final startMinutes = selectedStart.hour * 60 + selectedStart.minute;
                              final nowWibMinutes = nowWib.hour * 60 + nowWib.minute;
                              if (dateOnly.isBefore(todayWib)) {
                                setDialogState(
                                  () => errorText = 'Tanggal dan jam tujuan reschedule sudah lewat. Silakan pilih waktu yang akan datang.',
                                );
                                return;
                              }
                              if (dateOnly == todayWib && startMinutes <= nowWibMinutes) {
                                setDialogState(
                                  () => errorText = 'Tanggal dan jam tujuan reschedule sudah lewat. Silakan pilih waktu yang akan datang.',
                                );
                                return;
                              }
                              if (endTotal <= startMinutes || endTotal > 24 * 60) {
                                setDialogState(
                                  () => errorText = 'Jam yang dipilih tidak sesuai dengan durasi booking awal Anda (${booking.hours} jam). Silakan pilih rentang waktu selama ${booking.hours} jam.',
                                );
                                return;
                              }
                              setDialogState(() {
                                submitting = true;
                                errorText = null;
                              });
                              try {
                                final dateText = '${selectedDate.year}-${two(selectedDate.month)}-${two(selectedDate.day)}';
                                await ApiService.instance.requestReschedule(
                                  booking.id,
                                  requestedDate: dateText,
                                  requestedStartTime: startLabel,
                                  requestedEndTime: endLabel,
                                  note: note,
                                );
                                if (dialogContext.mounted) {
                                  Navigator.pop(dialogContext, true);
                                }
                              } on ApiException catch (e) {
                                if (dialogContext.mounted) {
                                  setDialogState(() {
                                    submitting = false;
                                    errorText = e.message;
                                  });
                                }
                              } catch (_) {
                                if (dialogContext.mounted) {
                                  setDialogState(() {
                                    submitting = false;
                                    errorText = 'Gagal mengirim pengajuan reschedule. Coba lagi.';
                                  });
                                }
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.55),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                      child: submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Ajukan Reschedule', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    if (submit != true || !mounted) return;
    await _refreshData(force: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Pengajuan reschedule berhasil dikirim. Menunggu persetujuan admin venue.',
        ),
        backgroundColor: AppColors.primary,
      ),
    );
  }

  TimeOfDay _parseTimeOfDay(String value) {
    final parts = value.trim().split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 9 : 9;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return TimeOfDay(hour: hour.clamp(0, 23), minute: minute.clamp(0, 59));
  }

  Future<String?> _extensionAvailabilityIssue(
    BookingModel booking,
    int hours,
  ) async {
    final courtId = booking.court?.id;
    if (courtId == null || courtId <= 0) return null;

    final endParts = booking.endTime.split(':');
    if (endParts.length < 2) return null;
    final endHour = int.tryParse(endParts[0]);
    final endMinute = int.tryParse(endParts[1]);
    if (endHour == null || endMinute == null) return null;

    final availability = await ApiService.instance.availability(
      courtId,
      booking.bookingDate,
    );

    final closingParts = availability.closing.trim().split(':');
    final closeHour = closingParts.isNotEmpty
        ? int.tryParse(closingParts[0])
        : null;
    final closeMinute = closingParts.length > 1
        ? int.tryParse(closingParts[1]) ?? 0
        : 0;
    if (closeHour != null) {
      final openingParts = availability.opening.trim().split(':');
      final openHour = openingParts.isNotEmpty ? int.tryParse(openingParts[0]) : null;
      final openMinute = openingParts.length > 1 ? (int.tryParse(openingParts[1]) ?? 0) : 0;
      final openTotal = (openHour ?? 0) * 60 + openMinute;
      final closeTotal = closeHour * 60 + closeMinute;

      var closeDay = 1;
      var closeH = closeHour;
      var closeM = closeMinute;
      // 00:00 = tutup akhir hari (24:00). Jika tutup <= buka, anggap lintas hari.
      if (closeTotal == 0) {
        closeDay = 2;
        closeH = 0;
        closeM = 0;
      } else if (openHour != null && closeTotal <= openTotal) {
        closeDay = 2;
      }

      final requestedEnd = DateTime(2000, 1, 1, endHour + hours, endMinute);
      final closingTime = DateTime(2000, 1, closeDay, closeH, closeM);
      if (requestedEnd.isAfter(closingTime)) {
        return 'Tidak bisa perpanjang $hours jam karena melebihi jam tutup venue (${availability.closing}).';
      }
    }

    for (var i = 0; i < hours; i++) {
      final start = DateTime(2000, 1, 1, endHour + i, endMinute);
      final finish = start.add(const Duration(hours: 1));
      final startLabel =
          '${start.hour.toString().padLeft(2, '0')}:${start.minute.toString().padLeft(2, '0')}';
      final endLabel =
          '${finish.hour.toString().padLeft(2, '0')}:${finish.minute.toString().padLeft(2, '0')}';

      AvailabilitySlot? slot;
      for (final s in availability.slots) {
        if (s.startTime == startLabel) {
          slot = s;
          break;
        }
      }

      if (slot == null) {
        return 'Tidak bisa perpanjang $hours jam. Slot $startLabel-$endLabel tidak tersedia (di luar jam operasional venue).';
      }
      if (!slot.available) {
        return 'Tidak bisa perpanjang $hours jam karena slot $startLabel-$endLabel sudah dibooking/jam bentrok.';
      }
    }

    return null;
  }

  Widget _hourAdjustButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: enabled ? Colors.white : Color(0xFFF3F4F6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: enabled ? AppColors.primary : context.appColors.border,
          ),
        ),
        child: Icon(
          icon,
          color: enabled ? AppColors.primary : context.appColors.textSecondary,
        ),
      ),
    );
  }

  Future<void> _submitReview(BookingModel booking) async {
    final result = await showAppRatingDialog(
      context,
      title: 'Beri Rating',
      message: 'Bagaimana pengalamanmu di ${booking.courtName}?',
    );
    if (result == null || !mounted) return;

    final comment = result.comment.trim();
    if (comment.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ulasan wajib diisi sebelum mengirim rating.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      await RatingApi.submitOrThrow(
        bookingId: booking.id,
        rating: result.rating,
        comment: comment,
      );
      if (!mounted) return;
      await _refreshData(force: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Terima kasih! Rating tersimpan.'),
          backgroundColor: AppColors.primary,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Rating gagal disimpan. Coba lagi.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

class _PaymentCountdown extends StatefulWidget {
  const _PaymentCountdown({required this.expiresAt, this.isCash = false, this.onExpired});
  final DateTime expiresAt;
  final bool isCash;
  final VoidCallback? onExpired;

  @override
  State<_PaymentCountdown> createState() => _PaymentCountdownState();
}

class _PaymentCountdownState extends State<_PaymentCountdown> {
  Timer? _timer;
  late Duration _remaining;
  bool _expiredNotified = false;

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didUpdateWidget(covariant _PaymentCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) {
      _expiredNotified = false;
      _tick();
    }
  }

  void _tick() {
    final diff = widget.expiresAt.difference(DateTime.now());
    final next = diff.isNegative ? Duration.zero : diff;
    if (!mounted) return;
    setState(() => _remaining = next);
    if (next == Duration.zero) {
      _timer?.cancel();
      if (!_expiredNotified) {
        _expiredNotified = true;
        widget.onExpired?.call();
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (h > 0) return '${h.toString().padLeft(2, '0')}:$m:$s';
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final expired = _remaining == Duration.zero;
    final bg = expired ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB);
    final border = expired ? const Color(0xFFFECACA) : const Color(0xFFFDE68A);
    final color = expired ? const Color(0xFFDC2626) : const Color(0xFFB45309);
    final icon = expired ? Icons.timer_off_outlined : Icons.timer_outlined;
    final label = expired
        ? 'Waktu pembayaran habis'
        : widget.isCash
        ? 'Batas konfirmasi pembayaran tunai di venue'
        : 'Selesaikan pembayaran sebelum waktu habis';
    final value = expired ? 'Kedaluwarsa' : _fmt(_remaining);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  expired
                      ? 'Silakan buat booking ulang jika masih diperlukan.'
                      : 'Batas waktu pembayaran',
                  style: TextStyle(
                    fontSize: 10,
                    color: color.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: border),
            ),
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}







