import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/api_config.dart';
import '../models/field_model.dart';
import '../models/promo_model.dart';
import '../models/review_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../utils/auth_guard.dart';
import '../widgets/app_network_image.dart';
import '../widgets/facility_badge.dart';
import '../widgets/photo_gallery_screen.dart';
import 'checkout_screen.dart';

/// Detail satu lapangan sebelum booking, mengikuti halaman `court-detail`
/// pada web: galeri, informasi lapangan, fasilitas, ulasan, lalu pilihan
/// tanggal serta jam mulai sampai jam selesai.
class CourtDetailScreen extends StatefulWidget {
  final CourtModel court;
  final FieldModel venue;

  const CourtDetailScreen({
    super.key,
    required this.court,
    required this.venue,
  });

  @override
  State<CourtDetailScreen> createState() => _CourtDetailScreenState();
}

class _CourtDetailScreenState extends State<CourtDetailScreen> {
  static const int _maxHours = 8;
  static const Color _green = Color(0xFF00A32A);
  static const Color _dark = Color(0xFF1E2A2B);
  static const Color _background = Color(0xFFF5F7FA);

  late final CourtModel _court = widget.court;
  late final FieldModel _venue = widget.venue;
  final PageController _pageController = PageController();

  DateTime _selectedDate = DateTime.now();
  int _photoIndex = 0;

  AvailabilityData? _availability;
  bool _loadingSlots = true;
  String? _slotsError;
  List<PromoModel> _promos = const [];
  PromoQuoteModel? _promoQuote;
  Object? _selectedPromoId; // null | 'auto' | int
  bool _loadingQuote = false;



  final Set<String> _selectedSlots = <String>{};

  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _fetchSlots();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }



  @override
  void dispose() {
    _clockTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  List<String> get _images {
    final images = _court.allImages;
    return images.isEmpty ? _venue.allImages : images;
  }

  List<AvailabilitySlot> get _slots => _availability?.slots ?? const [];

  String get _closing => _availability?.closing ?? '23:00';

  int get _pricePerHour => _priceForDateTime(
        _selectedDate,
        _selectedSlotObjects.isNotEmpty ? _selectedSlotObjects.first.startTime : null,
      );

  int _priceForDateTime(DateTime date, String? startTime) {
    final rulePrice = _matchPriceRule(date, startTime ?? (_slots.isNotEmpty ? _slots.first.startTime : '00:00'));
    if (rulePrice != null && rulePrice > 0) return rulePrice;

    final isSelectedDate =
        date.year == _selectedDate.year &&
        date.month == _selectedDate.month &&
        date.day == _selectedDate.day;

    final availabilityPrice = isSelectedDate ? (_availability?.price ?? 0) : 0;
    if (availabilityPrice > 0) return availabilityPrice;

    final base = _court.minPrice > 0 ? _court.minPrice : _court.price;
    return base;
  }

  int? _matchPriceRule(DateTime date, String startTime) {
    final rules = _court.priceRules;
    if (rules.isEmpty) return null;
    final startMinutes = _toMinutes(startTime);
    final weekday = date.weekday; // 1=Mon..7=Sun
    final isWeekend = weekday == DateTime.saturday || weekday == DateTime.sunday;
    final dayNames = <int, List<String>>{
      1: ['mon', 'monday', 'senin'],
      2: ['tue', 'tuesday', 'selasa'],
      3: ['wed', 'wednesday', 'rabu'],
      4: ['thu', 'thursday', 'kamis'],
      5: ['fri', 'friday', 'jumat', 'jum\'at'],
      6: ['sat', 'saturday', 'sabtu'],
      7: ['sun', 'sunday', 'minggu'],
    };

    for (final rule in rules) {
      final type = rule.dayType.toLowerCase().trim();
      var dayMatch = type == 'all' || type.isEmpty;
      if (type == 'weekday') dayMatch = !isWeekend;
      if (type == 'weekend') dayMatch = isWeekend;
      if (type == 'custom' || (!dayMatch && rule.days.isNotEmpty)) {
        final names = dayNames[weekday] ?? const [];
        dayMatch = rule.days.any((d) {
          final dl = d.toLowerCase().trim();
          return names.any((n) => dl == n || dl.contains(n) || n.contains(dl));
        });
      }
      if (!dayMatch) continue;

      final ruleStart = _toMinutes(rule.startTime);
      final ruleEnd = _toMinutes(rule.endTime);
      final timeMatch = ruleEnd > ruleStart
          ? startMinutes >= ruleStart && startMinutes < ruleEnd
          : startMinutes >= ruleStart || startMinutes < ruleEnd;
      if (!timeMatch) continue;
      return rule.price;
    }
    return null;
  }

  int _toMinutes(String time) {
    final parts = time.split(':');
    final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return hour * 60 + minute;
  }

  String _formatMinutes(int minutes) {
    final hour = (minutes ~/ 60).toString().padLeft(2, '0');
    final minute = (minutes % 60).toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _formatRupiah(int value) =>
      'Rp ${value.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (match) => '${match[1]}.')}';

  bool _isPastSlot(String startTime) {
    final now = DateTime.now();
    final isToday =
        _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
    if (!isToday) return false;

    final minutes = _toMinutes(startTime);
    final slotTime = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    ).add(Duration(minutes: minutes));
    return !slotTime.isAfter(now);
  }

  List<AvailabilitySlot> get _selectedSlotObjects {
    final selected = _slots.where((s) => _selectedSlots.contains(s.startTime)).toList();
    selected.sort((a, b) => _toMinutes(a.startTime).compareTo(_toMinutes(b.startTime)));
    return selected;
  }

  int get _selectedHours => _selectedSlots.length;

  int get _selectedTotalPrice {
    final slots = _selectedSlotObjects;
    if (slots.isEmpty) return 0;
    var total = 0;
    for (final slot in slots) {
      total += _priceForDateTime(_selectedDate, slot.startTime);
    }
    return total;
  }

  int get _displayTotalPrice => _promoQuote?.total ?? _selectedTotalPrice;
  int get _displayOriginalPrice => _promoQuote?.originalTotal ?? _selectedTotalPrice;

  String? _selectedPromoName() {
    final id = _selectedPromoId;
    if (id == null) return null;
    if (id == 'auto') return 'Promo terbaik otomatis';
    for (final p in _promos) {
      if (p.id == id) return p.name;
    }
    for (final c in _promoQuote?.candidates ?? const []) {
      if (c.promoId == id) return c.name;
    }
    return 'Promo terpilih';
  }

  bool get _isSelectionContiguous {
    final selected = _selectedSlotObjects;
    if (selected.length <= 1) return true;
    for (var i = 1; i < selected.length; i++) {
      if (_toMinutes(selected[i].startTime) != _toMinutes(selected[i - 1].endTime)) {
        return false;
      }
    }
    return true;
  }

  List<List<AvailabilitySlot>> get _contiguousGroups {
    final selected = _selectedSlotObjects;
    if (selected.isEmpty) return const [];
    final groups = <List<AvailabilitySlot>>[];
    var current = <AvailabilitySlot>[selected.first];
    for (var i = 1; i < selected.length; i++) {
      final prev = selected[i - 1];
      final slot = selected[i];
      if (_toMinutes(slot.startTime) == _toMinutes(prev.endTime)) {
        current.add(slot);
      } else {
        groups.add(current);
        current = [slot];
      }
    }
    groups.add(current);
    return groups;
  }

  Future<void> _fetchSlots() async {
    if (!mounted) return;
    setState(() {
      _loadingSlots = true;
      _slotsError = null;
      _selectedSlots.clear();
      _promoQuote = null;
    });

    try {
      final date = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final data = await ApiService.instance.availability(
        _court.id,
        date,
        promoId: _selectedPromoId,
      );
      if (!mounted) return;
      setState(() {
        _availability = data;
        _promos = data.promos;
        _loadingSlots = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSlots = false;
        _slotsError = e.message;
      });
    }
  }

  Future<void> _refreshQuote() async {
    if (_selectedSlots.isEmpty) {
      if (mounted) setState(() => _promoQuote = null);
      return;
    }
    // Promo hanya aman untuk 1 booking (slot berurutan).
    if (_contiguousGroups.length != 1) {
      if (mounted) setState(() => _promoQuote = null);
      return;
    }
    setState(() => _loadingQuote = true);
    try {
      final date = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final slots = _selectedSlotObjects.map((s) => s.startTime).toList()..sort();
      final data = await ApiService.instance.availability(
        _court.id,
        date,
        selectedSlots: slots,
        startTime: slots.first,
        hours: slots.length,
        promoId: _selectedPromoId,
      );
      if (!mounted) return;
      setState(() {
        _availability = data;
        _promos = data.promos;
        _promoQuote = data.promoQuote;
        _loadingQuote = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQuote = false;
        _promoQuote = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: Colors.red));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingQuote = false;
        _promoQuote = null;
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked == null) return;
    setState(() => _selectedDate = picked);
    await _fetchSlots();
  }

  void _toggleSlot(int index) {
    final slot = _slots[index];
    if (!slot.available || _isPastSlot(slot.startTime)) return;
    setState(() {
      if (_selectedSlots.contains(slot.startTime)) {
        _selectedSlots.remove(slot.startTime);
      } else {
        _selectedSlots.add(slot.startTime);
      }
    });
    if (_contiguousGroups.length != 1 && _selectedPromoId != null) {
      setState(() {
        _selectedPromoId = null;
        _promoQuote = null;
      });
    } else {
      _refreshQuote();
    }
  }

  Future<void> _continueToCheckout() async {
    final groups = _contiguousGroups;
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih minimal satu jam bermain.'), backgroundColor: Colors.red),
      );
      return;
    }

    if (!await requireAuthenticatedUser(context) || !mounted) return;

    if (groups.length == 1) {
      final group = groups.first;
      final start = group.first.startTime;
      final end = group.last.endTime;
      final hours = group.length;
      // Pastikan quote terbaru tersedia (sumber harga final dari backend).
      if (_promoQuote == null && !_loadingQuote) {
        await _refreshQuote();
      }
      final quote = _promoQuote;
      final total = quote?.total ?? group.fold<int>(0, (sum, s) => sum + _priceForDateTime(_selectedDate, s.startTime));
      final original = quote?.originalTotal ?? total;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CheckoutScreen(
            lapanganId: _court.id,
            namaLapangan: '${_venue.name} - ${_court.displayName}',
            venueId: _venue.id,
            tanggal: DateFormat('yyyy-MM-dd').format(_selectedDate),
            jam: '$start - $end',
            jamMulai: start,
            durasiJam: hours,
            harga: _formatRupiah(total),
            originalTotal: original,
            discountAmount: quote?.discount ?? 0,
            totalPrice: total,
            promoId: _selectedPromoId,
            promoLabel: quote?.label,
            bonusHours: quote?.bonusHours ?? 0,
            bonusSlots: quote?.bonusSlots ?? const [],
            selectedPromoName: _selectedPromoName(),
          ),
        ),
      );
      return;
    }

    if (_selectedPromoId != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Promo hanya bisa dipakai untuk 1 booking dengan jam berurutan. Hapus promo atau pilih jam berurutan.'), backgroundColor: Colors.orange),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Booking Jam Terpisah'),
        content: Text(
          'Kamu memilih ${groups.length} blok waktu yang tidak berurutan. Sistem akan membuat ${groups.length} booking terpisah. Lanjutkan?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lanjutkan')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      for (final group in groups) {
        await ApiService.instance.createBooking(
          courtId: _court.id,
          date: DateFormat('yyyy-MM-dd').format(_selectedDate),
          startTime: group.first.startTime,
          hours: group.length,
          paymentMethod: 'Midtrans',
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${groups.length} booking berhasil dibuat. Silakan selesaikan pembayaran di riwayat booking.'),
          backgroundColor: const Color(0xFF00A32A),
        ),
      );
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: Colors.red));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal membuat booking: $e'), backgroundColor: Colors.red));
    }
  }

  void _openGallery(int index) {
    final images = _images;
    if (images.isEmpty) return;
    PhotoGalleryScreen.open(
      context,
      images: images,
      initialIndex: index,
      title: _court.displayName,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        title: const Text(
          'Detail Lapangan',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        leading: const BackButton(color: Colors.black),
        actions: [
          IconButton(
            tooltip: 'Muat ulang jadwal',
            onPressed: _loadingSlots ? null : _fetchSlots,
            icon: const Icon(Icons.refresh, color: _green),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          _buildGallery(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildInfoCard(),
                const SizedBox(height: 16),
                _buildPriceRulesCard(),
                if (_court.priceRules.isNotEmpty) const SizedBox(height: 16),
                _buildFacilitiesCard(),
                const SizedBox(height: 16),
                _buildBookingCard(),
                const SizedBox(height: 16),
                _buildReviewsCard(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildGallery() {
    final images = _images;
    if (images.isEmpty) {
      return Container(
        height: 220,
        color: const Color(0xFFEAF2ED),
        alignment: Alignment.center,
        child: Icon(
          _isBadminton ? Icons.sports_tennis_rounded : Icons.sports_soccer_rounded,
          size: 64,
          color: _green,
        ),
      );
    }

    return SizedBox(
      height: 240,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: images.length,
            onPageChanged: (index) => setState(() => _photoIndex = index),
            itemBuilder: (context, index) {
              return GestureDetector(
                onTap: () => _openGallery(index),
                child: AppNetworkImage(
                  images[index],
                  fit: BoxFit.cover,
                  fallbackIcon: Icons.stadium_outlined,
                ),
              );
            },
          ),
          Positioned(
            left: 14,
            bottom: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${_photoIndex + 1}/${images.length} foto',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Positioned(
            right: 14,
            bottom: 14,
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                onTap: () => _openGallery(_photoIndex),
                borderRadius: BorderRadius.circular(999),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.fullscreen_rounded,
                        size: 15,
                        color: Color(0xFF25613C),
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Lihat semua',
                        style: TextStyle(
                          color: Color(0xFF25613C),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (images.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 44,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(images.length, (index) {
                  final active = index == _photoIndex;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: active ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active ? Colors.white : Colors.white54,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  );
                }),
              ),
            ),
        ],
      ),
    );
  }

  bool get _isBadminton =>
      '${_court.type} ${_venue.type}'.toLowerCase().contains('badminton');

  Widget _buildInfoCard() {
    final rating = _court.rating > 0 ? _court.rating : _venue.rating;
    final reviewCount = _court.reviewCount > 0
        ? _court.reviewCount
        : _venue.reviewCount;
    final venueName = _court.venueName ?? _venue.name;
    final venueAddress = _court.venueAddress ?? _venue.address;
    final hasVenue = venueName.trim().isNotEmpty;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _chip(_court.type, background: const Color(0xFFEAF7EE)),
              const SizedBox(width: 8),
              _chip(
                _court.status,
                background: _court.status.toLowerCase() == 'tersedia'
                    ? const Color(0xFFEAF7EE)
                    : const Color(0xFFFFF4E5),
                foreground: _court.status.toLowerCase() == 'tersedia'
                    ? const Color(0xFF008C35)
                    : const Color(0xFFB45309),
              ),
              const Spacer(),
              const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 18),
              const SizedBox(width: 4),
              Text(
                rating > 0 ? rating.toStringAsFixed(1) : '-',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _dark,
                ),
              ),
              if (reviewCount > 0)
                Text(
                  ' ($reviewCount)',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _court.displayName,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: _dark,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _formatRupiah(_pricePerHour),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: _green,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '/ jam',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ),
            ],
          ),
          if (hasVenue) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FAF3),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFCCE8D5)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.stadium_outlined,
                    size: 18,
                    color: Color(0xFF14532D),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          venueName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: Color(0xFF14532D),
                          ),
                        ),
                        if (venueAddress != null &&
                            venueAddress.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            venueAddress,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.4,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if ((_court.areaType ?? '').isNotEmpty)
                _infoChip(Icons.wb_sunny_outlined, 'Area: ${_court.areaType}'),
              if ((_court.floorType ?? '').isNotEmpty)
                _infoChip(Icons.layers_outlined, 'Lantai: ${_court.floorType}'),
              _infoChip(
                _court.canBeBooked ? Icons.check_circle_outline : Icons.info_outline,
                _court.canBeBooked ? 'Bisa dibooking' : _court.operationalStatus,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _court.description,
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              color: Colors.grey.shade800,
            ),
          ),
        ],
      ),
    );
  }



  Widget _buildPriceRulesCard() {
    final rules = _court.priceRules;
    if (rules.isEmpty) return const SizedBox.shrink();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Aturan Harga Lapangan', Icons.sell_outlined),
          const SizedBox(height: 4),
          Text(
            'Harga dapat berbeda sesuai hari/jam. Pembayaran menyesuaikan tanggal yang dipilih.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
          ),
          const SizedBox(height: 12),
          ...rules.map((rule) => Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7FAF8),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE3ECE6)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rule.label,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _dark),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_dayTypeLabel(rule)}\n${rule.startTime} - ${rule.endTime}',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${_formatRupiah(rule.price)}/jam',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _green),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  String _dayTypeLabel(CourtPriceRuleModel rule) {
    switch (rule.dayType.toLowerCase()) {
      case 'weekday':
        return 'Weekday';
      case 'weekend':
        return 'Weekend';
      case 'all':
        return 'Semua hari';
      case 'custom':
        if (rule.days.isNotEmpty) return rule.days.join(', ');
        return 'Hari tertentu';
      default:
        if (rule.days.isNotEmpty) return rule.days.join(', ');
        return rule.dayType;
    }
  }

  Widget _buildFacilitiesCard() {
    if (_court.facilities.isEmpty) return const SizedBox.shrink();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Fasilitas Lapangan', Icons.checklist_rounded),
          const SizedBox(height: 14),
          Wrap(
            spacing: 4,
            runSpacing: 14,
            children: _court.facilities
                .map((facility) => FacilityBadge(name: facility))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Pilih Jadwal Bermain', Icons.event_available_rounded),
          const SizedBox(height: 4),
          Text(
            'Pilih tanggal, lalu jam mulai dan jam selesai bermain.',
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: _loadingSlots ? null : _pickDate,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FAF3),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFCCE8D5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.calendar_today_rounded, size: 17, color: _green),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      DateFormat('EEE, d MMM yyyy').format(_selectedDate),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _dark,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Color(0xFF14532D),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Pilih Jam (bisa lebih dari satu)',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            'Ketuk jam yang tersedia. Kamu bisa pilih jam terpisah, misalnya 08:00 dan 10:00.',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 8),
          _buildSlotGrid(),
          const SizedBox(height: 16),
          _buildPromoSelector(),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Jam Dipilih',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              if (_selectedSlots.isNotEmpty)
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectedSlots.clear();
                      _promoQuote = null;
                    });
                  },
                  child: const Text('Hapus pilihan'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_selectedSlots.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F9F8),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE7ECE9)),
              ),
              child: Text(
                'Pilih satu atau beberapa jam. Bisa pilih jam terpisah, misalnya 08:00 dan 10:00.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            )
          else
            _buildSummary(),
        ],
      ),
    );
  }

  Widget _buildSlotGrid() {
    if (_loadingSlots) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2, color: _green),
          ),
        ),
      );
    }

    if (_slotsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _slotsError!,
            style: TextStyle(fontSize: 12, color: Colors.red.shade700),
          ),
          TextButton.icon(
            onPressed: _fetchSlots,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Coba lagi'),
          ),
        ],
      );
    }

    if (_slots.isEmpty) {
      return Text(
        'Tidak ada jadwal pada tanggal ini. Coba pilih tanggal lain.',
        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _slots.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        childAspectRatio: 2.05,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemBuilder: (context, index) {
        final slot = _slots[index];
        final booked = !slot.available;
        final past = _isPastSlot(slot.startTime);
        final selected = _selectedSlots.contains(slot.startTime);

        Color border;
        Color background;
        Color foreground;

        if (booked) {
          border = const Color(0xFFDC2626);
          background = const Color(0xFFFEE2E2);
          foreground = const Color(0xFF991B1B);
        } else if (past) {
          border = const Color(0xFFD1D5DB);
          background = const Color(0xFFF3F4F6);
          foreground = const Color(0xFF9CA3AF);
        } else if (selected) {
          border = const Color(0xFF15803D);
          background = const Color(0xFFBBF7D0);
          foreground = const Color(0xFF14532D);
        } else {
          border = const Color(0xFF16A34A);
          background = const Color(0xFFDCFCE7);
          foreground = const Color(0xFF166534);
        }

        return Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: BorderSide(color: border, width: selected ? 2.2 : 1),
          ),
          child: InkWell(
            onTap: booked || past ? null : () => _toggleSlot(index),
            borderRadius: BorderRadius.circular(9),
            child: Center(
              child: Text(
                slot.startTime,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: foreground),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPromoSelector() {
    final hasSelection = _selectedSlots.isNotEmpty;
    final canUsePromo = hasSelection && _contiguousGroups.length == 1;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE3ECE6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Promo', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 4),
          Text(
            canUsePromo
                ? 'Pilih promo untuk jadwal ini. Harga final mengikuti perhitungan backend.'
                : 'Pilih jam berurutan terlebih dahulu untuk memakai promo.',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _selectedPromoId == null
                ? 'none'
                : (_selectedPromoId == 'auto' ? 'auto' : _selectedPromoId.toString()),
            isExpanded: true,
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            items: [
              const DropdownMenuItem<String>(value: 'none', child: Text('Tanpa promo')),
              const DropdownMenuItem<String>(value: 'auto', child: Text('Promo terbaik otomatis')),
              ..._promos.map((p) => DropdownMenuItem<String>(
                    value: p.id.toString(),
                    child: Text('${p.name} (${p.valueLabel ?? p.typeLabel ?? 'Promo'})', overflow: TextOverflow.ellipsis),
                  )),
            ],
            onChanged: !canUsePromo
                ? null
                : (value) {
                    setState(() {
                      if (value == null || value == 'none') {
                        _selectedPromoId = null;
                      } else if (value == 'auto') {
                        _selectedPromoId = 'auto';
                      } else {
                        _selectedPromoId = int.tryParse(value);
                      }
                    });
                    _refreshQuote();
                  },
          ),
          if (_promoQuote?.label != null && _selectedPromoId != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _promoQuote!.label!,
                style: const TextStyle(fontSize: 12, color: Color(0xFF166534), fontWeight: FontWeight.w600),
              ),
            ),
          if (hasSelection && canUsePromo && _promos.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Belum ada promo aktif untuk lapangan ini.', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            ),
        ],
      ),
    );
  }

  Widget _buildSummary() {
    final slots = _selectedSlotObjects;
    final groups = _contiguousGroups;
    final total = _displayTotalPrice;
    final original = _displayOriginalPrice;
    final hours = slots.length;
    final quote = _promoQuote;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFF0FAF3), Color(0xFFE4F6EA)]),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCCE8D5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _summaryRow('Tanggal', DateFormat('d MMM yyyy').format(_selectedDate)),
          const SizedBox(height: 8),
          _summaryRow('Jumlah jam', '$hours jam'),
          const SizedBox(height: 8),
          _summaryRow(
            'Jam dipilih',
            slots.map((s) => s.startTime).join(', '),
          ),
          if (groups.length > 1) ...[
            const SizedBox(height: 8),
            _summaryRow('Blok booking', '${groups.length} booking terpisah'),
          ],
          if (quote != null && quote.hasDiscount) ...[
            const SizedBox(height: 8),
            _summaryRow('Harga normal', _formatRupiah(original)),
            const SizedBox(height: 8),
            _summaryRow('Diskon promo', '-${_formatRupiah(quote.discount)}', valueColor: const Color(0xFFDC2626)),
          ],
          if (quote != null && quote.hasBonus) ...[
            const SizedBox(height: 8),
            _summaryRow('Bonus jam', 'Gratis +${quote.bonusHours} jam', valueColor: _green),
            if (quote.bonusSlots.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Slot bonus: ${quote.bonusSlots.map((s) => s['start_time']).join(', ')}',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                ),
              ),
          ],
          const SizedBox(height: 8),
          _summaryRow('Total bayar', _formatRupiah(total), valueColor: _green, bold: true),
          if (_loadingQuote)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Menghitung promo...', style: TextStyle(fontSize: 11, color: Color(0xFF166534))),
            ),
          if (groups.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Jam tidak berurutan akan dibuat sebagai beberapa booking terpisah. Promo tidak bisa dipakai untuk mode ini.',
                style: TextStyle(fontSize: 11, color: Colors.orange.shade800),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    Color? valueColor,
    bool bold = false,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          ),
        ),
        Text(
          value,
          textAlign: TextAlign.right,
          style: TextStyle(
            fontSize: bold ? 15 : 12,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            color: valueColor ?? _dark,
          ),
        ),
      ],
    );
  }

  Widget _buildReviewsCard() {
    final reviews = _court.reviews;
    final average = _court.rating > 0
        ? _court.rating
        : (reviews.isEmpty
              ? 0.0
              : reviews.fold<int>(0, (sum, item) => sum + item.rating) /
                    reviews.length);

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Ulasan Pemain', Icons.forum_outlined),
          const SizedBox(height: 10),
          if (reviews.isEmpty)
            Text(
              'Belum ada ulasan untuk lapangan ini.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            )
          else ...[
            Row(
              children: [
                Text(
                  average.toStringAsFixed(1),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF14532D),
                    height: 1,
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStars(average, size: 14),
                    const SizedBox(height: 3),
                    Text(
                      '${reviews.length} ulasan pemain',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...reviews.take(4).map(_buildReviewTile),
          ],
        ],
      ),
    );
  }

  Widget _buildReviewTile(ReviewModel review) {
    final photoUrl = ApiConfig.resolveMediaUrl(review.userPhotoUrl);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFCFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE7ECE9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: const Color(0xFF168653),
                foregroundImage: photoUrl == null ? null : NetworkImage(photoUrl),
                onForegroundImageError: photoUrl == null ? null : (_, _) {},
                child: Text(
                  review.initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  review.userName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _dark,
                  ),
                ),
              ),
              Text(
                review.relativeTime,
                style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
              ),
            ],
          ),
          const SizedBox(height: 7),
          _buildStars(review.rating.toDouble(), size: 12),
          if (review.message.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              review.message,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Colors.grey.shade800,
              ),
            ),
          ],
          if (review.replyMessage != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FAF3),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                'Balasan pengelola: ${review.replyMessage}',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: Colors.grey.shade800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStars(double value, {double size = 14}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final star = index + 1;
        final IconData icon;
        if (value >= star) {
          icon = Icons.star_rounded;
        } else if (value >= star - 0.5) {
          icon = Icons.star_half_rounded;
        } else {
          icon = Icons.star_border_rounded;
        }
        return Icon(icon, size: size, color: const Color(0xFFF59E0B));
      }),
    );
  }

  Widget _buildBottomBar() {
    final ready = _selectedSlots.isNotEmpty;
    final total = _displayTotalPrice;
    final original = _displayOriginalPrice;
    final hasDiscount = _promoQuote != null && _promoQuote!.discount > 0;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.07),
              blurRadius: 16,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ready ? 'Total ${_selectedSlots.length} jam' : 'Belum ada jadwal',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  if (ready && hasDiscount)
                    Text(
                      _formatRupiah(original),
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade500, decoration: TextDecoration.lineThrough),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    ready ? _formatRupiah(total) : _formatRupiah(0),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: _green,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 46,
              child: ElevatedButton(
                onPressed: ready ? _continueToCheckout : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFCBD5D0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  elevation: 0,
                ),
                child: const Text(
                  'Lanjut Booking',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7ECE9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _sectionTitle(String text, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 20, color: _green),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _dark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _infoChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF475569)),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
          ),
        ],
      ),
    );
  }

  Widget _chip(
    String text, {
    Color background = const Color(0xFFEAF7EE),
    Color foreground = const Color(0xFF008C35),
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }
}
