import 'dart:async';

import 'package:flutter/material.dart';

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

  static const _filters = <({String key, String label})>[
    (key: 'semua', label: 'Semua'),
    (key: 'menunggu_pembayaran', label: 'Menunggu Pembayaran'),
    (key: 'menunggu_konfirmasi', label: 'Menunggu Konfirmasi'),
    (key: 'lunas', label: 'Lunas'),
    (key: 'selesai', label: 'Selesai'),
    (key: 'dibatalkan', label: 'Dibatalkan'),
  ];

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
        final endMinutes = endHour * 60 + endMinute;
        final closeMinutes = closeHour * 60 + closeMinute;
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
    return all.where((b) => b.bookingStatusKey == _statusFilter).toList();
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
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: const Color(0xFF00A32A).withValues(alpha: 0.22),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : const [],
            ),
            child: ChoiceChip(
              label: Text(f.$2),
              selected: selected,
              showCheckmark: false,
              onSelected: (_) => setState(() => _statusFilter = f.$1),
              selectedColor: const Color(0xFF00A32A),
              labelStyle: TextStyle(
                color: selected ? Colors.white : const Color(0xFF475569),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
              backgroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              side: BorderSide(
                color: selected
                    ? const Color(0xFF00A32A)
                    : const Color(0xFFE2E8F0),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          );
        },
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemCount: _bookingFilters.length,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F6),
      appBar: AppBar(
        title: const Text(
          'Riwayat Booking',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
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
                              style: TextStyle(color: Colors.grey.shade700),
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
                  const filters = [
                    ('semua', 'Semua'),
                    ('menunggu', 'Menunggu'),
                    ('lunas', 'Lunas'),
                    ('selesai', 'Selesai'),
                    ('dibatalkan', 'Dibatalkan'),
                  ];
                  return Column(
                    children: [
                      _buildFilterChips(),
                      Expanded(
                        child: RefreshIndicator(
                          color: const Color(0xFF00A32A),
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
                                      _historyCard(filtered[i]),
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

  Widget _buildFilterBar() {
    return Container(
      color: Colors.white,
      child: SizedBox(
        height: 56,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          scrollDirection: Axis.horizontal,
          itemBuilder: (_, i) {
            final f = _filters[i];
            final selected = _statusFilter == f.key;
            return ChoiceChip(
              label: Text(f.label),
              selected: selected,
              onSelected: (_) => setState(() => _statusFilter = f.key),
              selectedColor: const Color(0xFF00A32A),
              showCheckmark: false,
              labelStyle: TextStyle(
                color: selected ? Colors.white : const Color(0xFF44535A),
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
              backgroundColor: const Color(0xFFF3F6F5),
              side: BorderSide(
                color: selected
                    ? const Color(0xFF00A32A)
                    : const Color(0xFFDDE6E2),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6),
            );
          },
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemCount: _filters.length,
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool noData) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 56,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            Text(
              noData
                  ? 'Belum ada riwayat booking.'
                  : 'Tidak ada booking untuk filter ini.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (noData) ...[
              const SizedBox(height: 4),
              Text(
                'Booking kamu akan muncul di sini.',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Color _statusColor(String key) {
    switch (key) {
      case 'menunggu_pembayaran':
        return const Color(0xFFF59E0B);
      case 'menunggu_konfirmasi':
        return const Color(0xFF2563EB);
      case 'lunas':
        return const Color(0xFF00A32A);
      case 'selesai':
        return const Color(0xFF64748B);
      case 'dibatalkan':
        return const Color(0xFFDC2626);
      default:
        return Colors.grey;
    }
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
        return const Color(0xFF00A32A);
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
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFEAF2EC)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F2D22).withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(
              color: Color(0xFFEAF7EE),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.sports_soccer_rounded,
              color: Color(0xFF00A32A),
              size: 44,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E2A2B),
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
                  backgroundColor: const Color(0xFF00A32A),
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
                foregroundColor: const Color(0xFF00A32A),
                side: const BorderSide(color: Color(0xFF00A32A)),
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
    final statusColor = _statusColor(statusKey);
    final images = booking.galleryImages;
    final status = statusKey;
    final canPay =
        booking.isActive &&
        booking.paymentMethod.toLowerCase() == 'midtrans' &&
        status == 'menunggu_pembayaran';
    final canCancel =
        booking.isActive &&
        !booking.isCancelled &&
        const {'menunggu_pembayaran', 'menunggu_konfirmasi'}.contains(status);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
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
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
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
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E2A2B),
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                size: 14,
                                color: Color(0xFF6B7C85),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  booking.venueName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF6B7C85),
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
                        color: const Color(0xFFF3F7F5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2EAE6)),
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
                    color: const Color(0xFFF8FAF9),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFEDF2EF)),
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
                      color: const Color(0xFFFFF8ED),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE7C2)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.more_time_rounded,
                          size: 16,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _formatExtensionSummary(booking),
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF92400E),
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
                  ),
                ],
                if (_pendingExtension(booking) case final pending?)
                  if (pending.paymentExpiresAt case final expiresAt?) ...[
                    const SizedBox(height: 10),
                    _PaymentCountdown(
                      expiresAt: expiresAt,
                      isCash: pending.isCash,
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
              fallbackIconColor: Colors.grey.shade400,
              backgroundColor: const Color(0xFFE9EFEC),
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
                      const Icon(
                        Icons.photo_library_outlined,
                        size: 12,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${images.length} foto',
                        style: const TextStyle(
                          color: Colors.white,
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
                      style: const TextStyle(
                        color: Colors.white,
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
                            color: Color(0xFF00A32A),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Lihat foto',
                            style: TextStyle(
                              color: Color(0xFF00A32A),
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
              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7C85)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF24333A),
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
          const Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: Color(0xFF7A8A91),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7C85)),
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
                style: _outlineStyle(const Color(0xFF334155)),
                label: const Text('Lihat Detail'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: showTicket ? () => _openTicket(booking) : null,
                icon: const Icon(Icons.confirmation_number_outlined, size: 18),
                style: _outlineStyle(const Color(0xFF00A32A)),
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
                style: _outlineStyle(const Color(0xFF475569)),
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
                            ? const Color(0xFF94A3B8)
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
        if (extendBlocked) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    extendBlockReason,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFB91C1C),
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (booking.openMatchId != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.groups_outlined,
                size: 16,
                color: Color(0xFF00A32A),
              ),
              const SizedBox(width: 6),
              Text(
                'Sudah membuat Open Match',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade700,
                ),
              ),
            ],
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
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
          ),
      ],
    );
  }

  ButtonStyle _outlineStyle(Color color) {
    return OutlinedButton.styleFrom(
      foregroundColor: color,
      disabledForegroundColor: Colors.grey.shade400,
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
        title: const Text('Perpanjangan Tidak Tersedia'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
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
      backgroundColor: Colors.white,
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
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Detail Booking',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E2A2B),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded),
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
                  const SizedBox(height: 14),
                ],
                Text(
                  booking.courtName,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E2A2B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  booking.venueName,
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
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
                  const SizedBox(height: 10),
                  const Text(
                    'Riwayat Perpanjangan',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  ...booking.extensions.map(
                    (e) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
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
                  color: const Color(0xFF00A32A),
                  enabled: booking.canShowTicket,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openTicket(booking);
                  },
                ),
                _detailAction(
                  icon: Icons.print_outlined,
                  label: 'Cetak Struk',
                  color: const Color(0xFF475569),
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
                    color: Colors.grey.shade600,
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
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF24333A),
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
            disabledForegroundColor: Colors.grey.shade400,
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
          style: TextStyle(color: Colors.grey.shade700),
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
            title: const Row(
              children: [
                Icon(Icons.more_time_rounded, color: Color(0xFF00A32A)),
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
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F7FA),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          booking.courtName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: Color(0xFF1E2A2B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${booking.bookingDate} - ${booking.timeLabel}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Voucher Jam Bermain (opsional)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1E2A2B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (playtimeVouchers.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        'Belum ada voucher jam bermain yang bisa dipakai untuk venue ini.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    )
                  else
                    DropdownButtonFormField<int?>(
                      value: selectedVoucherId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Tanpa voucher'),
                        ),
                        ...playtimeVouchers.map((v) {
                          final id = (v['id'] as num?)?.toInt();
                          final title = (v['reward_title'] ?? 'Voucher')
                              .toString();
                          final hours = (v['free_hours'] as num?)?.toInt() ?? 1;
                          return DropdownMenuItem<int?>(
                            value: id,
                            child: Text('$title (+$hours jam)'),
                          );
                        }),
                      ],
                      onChanged: (value) => setDialogState(() {
                        selectedVoucherId = value;
                        if (value != null) {
                          for (final v in playtimeVouchers) {
                            if ((v['id'] as num?)?.toInt() == value) {
                              selectedHours =
                                  (v['free_hours'] as num?)?.toInt() ??
                                  selectedHours;
                              break;
                            }
                          }
                        }
                      }),
                    ),
                  const SizedBox(height: 14),
                  const Text(
                    'Pilih tambahan durasi',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1E2A2B),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _hourAdjustButton(
                        icon: Icons.remove_rounded,
                        enabled: selectedVoucherId == null && selectedHours > 1,
                        onTap: () => setDialogState(() => selectedHours--),
                      ),
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 20),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF7EE),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '$effectiveHours Jam',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF00A32A),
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
                  const SizedBox(height: 8),
                  Center(
                    child: Text(
                      selectedVoucherId == null
                          ? 'Maksimal 8 jam'
                          : 'Durasi mengikuti voucher',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF7EE),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBFE5CB)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.stars_rounded,
                          color: Color(0xFF00A32A),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Anda akan mendapatkan +${RewardRules.kBookingRewardPoints} Poin dari transaksi perpanjangan ini setelah berhasil.',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF166534),
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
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
                }),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00A32A),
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
      );
      if (!mounted) return;
      final extension = created.extension;

      if (!created.requiresPayment) {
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
            backgroundColor: const Color(0xFF00A32A),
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
      final requestedEnd = DateTime(2000, 1, 1, endHour + hours, endMinute);
      final closingTime = DateTime(2000, 1, 1, closeHour, closeMinute);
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
          color: enabled ? Colors.white : const Color(0xFFF3F4F6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: enabled ? const Color(0xFF00A32A) : const Color(0xFFE5E7EB),
          ),
        ),
        child: Icon(
          icon,
          color: enabled ? const Color(0xFF00A32A) : Colors.grey.shade400,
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

    if (result.comment.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ulasan wajib diisi sebelum mengirim rating.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final ok = await RatingApi.submit(
      fieldId: booking.court?.id ?? 0,
      bookingId: booking.id,
      rating: result.rating,
      comment: result.comment,
    );
    if (!mounted) return;
    if (ok) {
      await _refreshData(force: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Terima kasih! Rating tersimpan.'),
          backgroundColor: Color(0xFF00A32A),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Rating gagal disimpan.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

class _PaymentCountdown extends StatefulWidget {
  const _PaymentCountdown({required this.expiresAt, this.isCash = false});
  final DateTime expiresAt;
  final bool isCash;

  @override
  State<_PaymentCountdown> createState() => _PaymentCountdownState();
}

class _PaymentCountdownState extends State<_PaymentCountdown> {
  Timer? _timer;
  late Duration _remaining;

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didUpdateWidget(covariant _PaymentCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) _tick();
  }

  void _tick() {
    final diff = widget.expiresAt.difference(DateTime.now());
    final next = diff.isNegative ? Duration.zero : diff;
    if (!mounted) return;
    setState(() => _remaining = next);
    if (next == Duration.zero) {
      _timer?.cancel();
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


