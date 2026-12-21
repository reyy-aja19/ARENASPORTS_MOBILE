import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:intl/intl.dart';

import '../config/api_config.dart';
import '../models/field_model.dart';
import '../models/promo_model.dart';
import '../models/review_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../utils/auth_guard.dart';
import '../widgets/app_network_image.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/facility_badge.dart';
import '../widgets/photo_gallery_screen.dart';
import '../widgets/custom_date_picker_sheet.dart';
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
  static const Color _green = AppColors.primary;
  static const Color _dark = AppColors.textPrimary;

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
  int? _selectedPromoId; // null | int (promo dipilih user)
  bool _loadingQuote = false;
  List<Map<String, dynamic>> _discountVouchers = const [];
  int? _selectedVoucherId;
  bool _loadingVouchers = true;
  String _discountTab = 'promo'; // 'promo' | 'voucher'



  final Set<String> _selectedSlots = <String>{};

  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _fetchSlots();
    _loadDiscountVouchers();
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


  int get _pricePerHour => _priceForDateTime(
        _selectedDate,
        _selectedSlotObjects.isNotEmpty ? _selectedSlotObjects.first.startTime : null,
      );

  int _priceForDateTime(DateTime date, String? startTime) {
    final normalized = (startTime ?? '').trim();
    final rulePrice = _matchPriceRule(
      date,
      normalized.isNotEmpty ? normalized : (_slots.isNotEmpty ? _slots.first.startTime : '00:00'),
    );
    if (rulePrice != null && rulePrice > 0) return rulePrice;

    // Gunakan harga per-slot dari availability (lebih akurat per jam).
    if (normalized.isNotEmpty) {
      for (final slot in _slots) {
        if (slot.startTime == normalized && slot.price > 0) {
          return slot.price;
        }
      }
    }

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

  String _formatRupiah(int value) =>
      'Rp ${value.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (match) => '${match[1]}.')}';

  DateTime _nowWib() => DateTime.now().toUtc().add(const Duration(hours: 7));

  bool _isPastSlot(String startTime) {
    final nowWib = _nowWib();
    final isToday =
        _selectedDate.year == nowWib.year &&
        _selectedDate.month == nowWib.month &&
        _selectedDate.day == nowWib.day;
    if (!isToday) return false;

    final minutes = _toMinutes(startTime);
    final slotTime = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    ).add(Duration(minutes: minutes));
    final nowWibLocal = DateTime(
      nowWib.year,
      nowWib.month,
      nowWib.day,
      nowWib.hour,
      nowWib.minute,
      nowWib.second,
    );
    // Jam sudah lewat / sedang berjalan tidak bisa dipilih (WIB).
    return !slotTime.isAfter(nowWibLocal);
  }

  List<AvailabilitySlot> get _selectedSlotObjects {
    final selected = _slots.where((s) => _selectedSlots.contains(s.startTime)).toList();
    selected.sort((a, b) => _toMinutes(a.startTime).compareTo(_toMinutes(b.startTime)));
    return selected;
  }


  int get _selectedTotalPrice {
    final slots = _selectedSlotObjects;
    if (slots.isEmpty) return 0;
    var total = 0;
    for (final slot in slots) {
      total += _priceForDateTime(_selectedDate, slot.startTime);
    }
    return total;
  }

  Map<String, dynamic>? get _selectedVoucher {
    if (_selectedVoucherId == null) return null;
    for (final v in _discountVouchers) {
      if ((v['id'] as num?)?.toInt() == _selectedVoucherId) {
        return Map<String, dynamic>.from(v);
      }
    }
    return null;
  }

  int _readDiscountPercent(Map<String, dynamic> v) {
    final reward = v['reward'] is Map
        ? Map<String, dynamic>.from(v['reward'] as Map)
        : const <String, dynamic>{};
    final raw = v['discount_percent'] ??
        v['discountPercent'] ??
        reward['discount_percent'] ??
        reward['discountPercent'] ??
        reward['percent'];
    final percent = (raw as num?)?.toInt() ?? int.tryParse('${raw ?? ''}') ?? 0;
    return percent.clamp(0, 100);
  }

  int get _selectedVoucherPercent {
    final v = _selectedVoucher;
    if (v == null) return 0;
    return _readDiscountPercent(v);
  }

  int get _voucherDiscountAmount {
    if (_selectedVoucherId == null) return 0;
    final percent = _selectedVoucherPercent;
    final original = _selectedTotalPrice;
    if (percent <= 0 || original <= 0) return 0;
    final discount = ((original * percent) / 100).round();
    if (discount < 0) return 0;
    if (discount > original) return original;
    return discount;
  }

  int get _displayTotalPrice {
    final quote = _promoQuote;
    if (_selectedPromoId != null && quote != null && quote.promoId == _selectedPromoId) {
      return quote.total;
    }
    if (_selectedVoucherId != null) {
      final total = _selectedTotalPrice - _voucherDiscountAmount;
      return total < 0 ? 0 : total;
    }
    return _selectedTotalPrice;
  }

  int get _displayOriginalPrice {
    final quote = _promoQuote;
    if (_selectedPromoId != null && quote != null && quote.promoId == _selectedPromoId) {
      return quote.originalTotal;
    }
    return _selectedTotalPrice;
  }

  PromoModel? _selectedPromo() {
    final id = _selectedPromoId;
    if (id == null) return null;
    for (final p in _promos) {
      if (p.id == id) return p;
    }
    return null;
  }

  String? _selectedPromoName() {
    final selected = _selectedPromo();
    if (selected != null) return selected.name;
    final id = _selectedPromoId;
    if (id == null) return null;
    for (final c in _promoQuote?.candidates ?? const []) {
      if (c.promoId == id) return c.name;
    }
    return null;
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

  List<PromoModel> _dedupePromos(List<PromoModel> promos) {
    final seen = <int>{};
    final out = <PromoModel>[];
    for (final p in promos) {
      if (p.id <= 0 || !seen.add(p.id)) continue;
      out.add(p);
    }
    return out;
  }

  Future<void> _loadDiscountVouchers() async {
    try {
      final data = await ApiService.instance.rewards();
      if (!mounted) return;
      final vouchers = data.redemptions.where((r) {
        final type = (r['reward_type'] ?? r['reward']?['type'] ?? '').toString();
        final used = r['is_used'] == true || r['used_at'] != null;
        final expired = r['is_expired'] == true || (r['status'] ?? '').toString().toLowerCase() == 'kedaluwarsa';
        final canUse = r['can_use'] == true;
        final venueId = (r['venue_id'] as num?)?.toInt();
        final isGlobal = venueId == null || venueId == 0;
        final venueOk = isGlobal || venueId == _venue.id;
        return type == 'discount_voucher' && !used && !expired && canUse && venueOk;
      }).toList();
      setState(() {
        _discountVouchers = vouchers;
        _loadingVouchers = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingVouchers = false);
    }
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
      );
      if (!mounted) return;
      setState(() {
        _availability = data;
        _promos = _dedupePromos(data.promos);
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
    // Promo/voucher divalidasi server untuk seluruh slot terpilih dalam 1 checkout (termasuk non-berurutan).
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
        promoId: _selectedPromoId, // null = harga normal (tanpa promo)
      );
      if (!mounted) return;
      var quote = data.promoQuote;
      // Jika promo terpilih ternyata tidak lagi memenuhi syarat, reset ke harga normal.
      if (_selectedPromoId != null && (quote == null || quote.promoId != _selectedPromoId || (!quote.hasDiscount && !quote.hasBonus))) {
        quote = null;
        final normal = await ApiService.instance.availability(
          _court.id,
          date,
          selectedSlots: slots,
          startTime: slots.first,
          hours: slots.length,
        );
        if (!mounted) return;
        setState(() {
          _availability = normal;
          _promos = _dedupePromos(normal.promos);
          _promoQuote = normal.promoQuote;
          _selectedPromoId = null;
          _loadingQuote = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Promo tidak memenuhi syarat untuk jadwal ini. Harga kembali normal.'), backgroundColor: Colors.orange),
        );
        return;
      }
      setState(() {
        _availability = data;
        _promos = _dedupePromos(data.promos);
        _promoQuote = quote;
        _loadingQuote = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQuote = false;
        _promoQuote = null;
        _selectedPromoId = null;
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
    if (_isMaintenanceStatus) return;
    final nowUtc = DateTime.now().toUtc();
    final wib = nowUtc.add(const Duration(hours: 7));
    final todayWib = DateTime(wib.year, wib.month, wib.day);

    final picked = await CustomDatePickerSheet.show(
      context,
      initialDate: _selectedDate,
      firstDate: todayWib,
      lastDate: todayWib.add(const Duration(days: 30)),
    );
    if (picked == null) return;
    setState(() => _selectedDate = picked);
    await _fetchSlots();
  }

  bool get _isMaintenanceStatus {
    final op = _court.operationalStatus.toLowerCase();
    return const {'perbaikan', 'perawatan', 'maintenance'}.contains(op);
  }

  void _toggleSlot(int index) {
    if (_isMaintenanceStatus) return;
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

    final isMaintenance = const {'perbaikan', 'perawatan', 'maintenance'}
        .contains(_court.operationalStatus.toLowerCase());
    if (!_court.canBeBooked || isMaintenance) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lapangan sedang dalam perbaikan dan belum dapat dibooking.'), backgroundColor: Colors.red),
      );
      return;
    }

    if (!await requireAuthenticatedUser(context) || !mounted) return;

    final selectedSlots = _selectedSlotObjects.map((s) => s.startTime).toList()..sort();
    final first = _selectedSlotObjects.first;
    final last = _selectedSlotObjects.last;
    final hours = selectedSlots.length;
    final isContiguous = groups.length == 1;
    final displayJam = isContiguous
        ? '${first.startTime} - ${last.endTime}'
        : selectedSlots.join(', ');

    // Pastikan quote promo terbaru tersedia (hanya jika promo dipakai, bukan voucher).
    final usePromoQuote = _selectedPromoId != null && _selectedVoucherId == null;
    if (usePromoQuote && _promoQuote == null && !_loadingQuote) {
      await _refreshQuote();
    }
    final quote = usePromoQuote ? _promoQuote : null;
    final slotTotal = _selectedSlotObjects.fold<int>(0, (sum, s) => sum + _priceForDateTime(_selectedDate, s.startTime));
    final total = quote?.total ?? slotTotal;
    final original = quote?.originalTotal ?? slotTotal;
    if (total <= 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Harga lapangan belum tersedia. Booking belum dapat diproses.'), backgroundColor: Colors.red),
      );
      return;
    }
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CheckoutScreen(
          lapanganId: _court.id,
          namaLapangan: '${_venue.name} - ${_court.displayName}',
          venueId: _venue.id,
          tanggal: DateFormat('yyyy-MM-dd').format(_selectedDate),
          jam: displayJam,
          jamMulai: first.startTime,
          durasiJam: hours,
          selectedSlots: selectedSlots,
          harga: _formatRupiah(total),
          originalTotal: original,
          discountAmount: quote?.discount ?? 0,
          totalPrice: total,
          promoId: _selectedVoucherId != null ? null : _selectedPromoId,
          promoLabel: quote?.label,
          bonusHours: quote?.bonusHours ?? 0,
          bonusSlots: quote?.bonusSlots ?? const [],
          selectedPromoName: _selectedPromoName(),
          discountVoucherId: _selectedPromoId != null ? null : _selectedVoucherId,
        ),
      ),
    );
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
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        title: Text(
          'Detail Lapangan',
          style: TextStyle(color: context.appColors.textPrimary, fontWeight: FontWeight.bold),
        ),
        backgroundColor: context.appColors.surface,
        elevation: 0,
        leading: BackButton(color: context.appColors.textPrimary),
        actions: [
          IconButton(
            tooltip: 'Muat ulang jadwal',
            onPressed: _loadingSlots ? null : _fetchSlots,
            icon: const Icon(Icons.refresh, color: _green),
          ),
        ],
      ),
      body: ArenaRefreshIndicator(
        onRefresh: _fetchSlots,
        child: ListView(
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
                style: TextStyle(
                  color: context.appColors.surface,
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
              color: context.appColors.surface,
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

  String _normalizeAvailabilityLabel(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return 'Tersedia';
    final low = s.toLowerCase();
    if (low == 'tersedia' || low == 'beroperasi') return 'Tersedia';
    if (low == 'penuh') return 'Penuh';
    if (low == 'tutup' || low.contains('tutup')) return 'Tutup';
    if (low == 'perbaikan') return 'Perbaikan';
    if (low == 'perawatan') return 'Perawatan';
    if (low == 'maintenance') return 'Maintenance';
    return s;
  }

  String _effectiveCourtStatusLabel() {
    final op = _court.operationalStatus.toLowerCase();
    if (const {'perbaikan', 'perawatan', 'maintenance'}.contains(op)) {
      return _court.operationalStatus.trim().isEmpty ? 'Perbaikan' : _court.operationalStatus.trim();
    }
    if (!_venue.isOperational) {
      return _venue.operationalStatus.trim().isNotEmpty ? _venue.operationalStatus.trim() : 'Tutup';
    }
    if (op != 'beroperasi') {
      return _court.operationalStatus.trim().isNotEmpty ? _court.operationalStatus.trim() : 'Tidak Beroperasi';
    }
    if (!_venue.isOpenNow) {
      return 'Tutup';
    }
    return _normalizeAvailabilityLabel(_court.availabilityStatus);
  }

  bool get _isCourtClosedNow {
    final label = _effectiveCourtStatusLabel().toLowerCase();
    return label == 'tutup' || label.contains('tutup') || label == 'perbaikan' || label == 'perawatan' || label == 'maintenance' || label == 'tidak beroperasi';
  }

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
              _chip(_court.type, background: context.appColors.lightGreen),
              SizedBox(width: 8),
              Builder(builder: (context) {
                final statusLabel = _effectiveCourtStatusLabel();
                final low = statusLabel.toLowerCase();
                final isOpen = low == 'tersedia';
                final isWarn = low == 'penuh' || low == 'tutup' || low.contains('tutup');
                return _chip(
                  statusLabel,
                  background: isOpen
                      ? context.appColors.lightGreen
                      : (isWarn ? const Color(0xFFFFF4E5) : const Color(0xFFFEE2E2)),
                  foreground: isOpen
                      ? AppColors.primary
                      : (isWarn ? const Color(0xFFB45309) : const Color(0xFFB91C1C)),
                );
              }),
              const Spacer(),
              const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 18),
              const SizedBox(width: 4),
              Text(
                rating > 0 ? rating.toStringAsFixed(1) : '-',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: context.appColors.textPrimary,
                ),
              ),
              if (reviewCount > 0)
                Text(
                  ' ($reviewCount)',
                  style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _court.displayName,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: context.appColors.textPrimary,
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
                  style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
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
                color: context.appColors.isDark ? context.appColors.surfaceMuted : context.appColors.lightGreen,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.appColors.isDark ? context.appColors.border : const Color(0xFFCCE8D5)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.stadium_outlined,
                    size: 18,
                    color: context.appColors.isDark ? AppColors.primary : const Color(0xFF14532D),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          venueName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: context.appColors.isDark ? AppColors.primary : const Color(0xFF14532D),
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
                              color: context.appColors.textSecondary,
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
              Builder(builder: (context) {
                final statusLabel = _effectiveCourtStatusLabel();
                final low = statusLabel.toLowerCase();
                final isMaintenanceStatus = const {'perbaikan', 'perawatan', 'maintenance'}.contains(low);
                final isOutsideHours = !_venue.isOpenNow && _venue.isOperational && _court.operationalStatus.toLowerCase() == 'beroperasi';
                if (isMaintenanceStatus) {
                  return _infoChip(Icons.build_circle_outlined, 'Sedang Perbaikan');
                }
                if (isOutsideHours) {
                  return _infoChip(Icons.schedule_rounded, 'Tutup (Di Luar Jam)');
                }
                if (_isCourtClosedNow) {
                  return _infoChip(Icons.info_outline, statusLabel);
                }
                return _infoChip(
                  _court.canBeBooked ? Icons.check_circle_outline : Icons.info_outline,
                  _court.canBeBooked ? 'Bisa dibooking' : _court.operationalStatus,
                );
              }),
              ...(_court.courtFacilities.isNotEmpty ? _court.courtFacilities : _court.facilities)
                  .map((f) => _infoChip(Icons.check_circle_outline_rounded, f)),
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
            style: TextStyle(fontSize: 12, color: context.appColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 12),
          ...rules.map((rule) => Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.appColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.appColors.border),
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
                            style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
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
    final isVenueOperational = _venue.isOperational;
    final isCourtOperational = _court.operationalStatus.toLowerCase() == 'beroperasi';
    final isMaintenance = const {'perbaikan', 'perawatan', 'maintenance'}
        .contains(_court.operationalStatus.toLowerCase());
    final isBookingBlocked = !isVenueOperational || !isCourtOperational || isMaintenance;
    final blockedTitle = isMaintenance
        ? 'Lapangan sedang dalam perbaikan. Jadwal tidak dapat dibooking untuk sementara.'
        : (!isVenueOperational
            ? 'Venue sedang tutup / tidak beroperasi sementara. Jadwal tidak dapat dibooking.'
            : 'Lapangan sedang tidak beroperasi. Jadwal tidak dapat dibooking untuk sementara.');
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
              color: context.appColors.textSecondary,
            ),
          ),
          if (isBookingBlocked) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.isDark
                    ? const Color(0xFF33181B)
                    : const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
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
                    isMaintenance
                        ? Icons.build_circle_outlined
                        : Icons.pause_circle_outline,
                    color: context.isDark
                        ? const Color(0xFFF87171)
                        : const Color(0xFFDC2626),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      blockedTitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.isDark
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFF991B1B),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          InkWell(
            onTap: (_loadingSlots || _isMaintenanceStatus) ? null : _pickDate,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                color: _isMaintenanceStatus
                    ? (context.isDark ? const Color(0xFF1E2A27) : const Color(0xFFF3F4F6))
                    : (context.appColors.isDark ? context.appColors.surfaceMuted : context.appColors.lightGreen),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isMaintenanceStatus
                      ? (context.isDark ? const Color(0xFF3A4743) : const Color(0xFFD1D5DB))
                      : (context.appColors.isDark ? context.appColors.border : const Color(0xFFCCE8D5)),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_rounded,
                    size: 17,
                    color: _isMaintenanceStatus
                        ? (context.isDark ? const Color(0xFF7B8A86) : const Color(0xFF9CA3AF))
                        : _green,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      DateFormat('EEE, d MMM yyyy').format(_selectedDate),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _isMaintenanceStatus
                            ? (context.isDark ? const Color(0xFF7B8A86) : const Color(0xFF9CA3AF))
                            : context.appColors.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: _isMaintenanceStatus
                        ? (context.isDark ? const Color(0xFF7B8A86) : const Color(0xFF9CA3AF))
                        : (context.appColors.isDark ? context.appColors.textPrimary : const Color(0xFF14532D)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Pilih Jam (bisa lebih dari satu)',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: context.appColors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Ketuk jam yang tersedia. Kamu bisa pilih jam terpisah, misalnya 08:00 dan 10:00.',
            style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
          ),
          const SizedBox(height: 8),
          _buildSlotGrid(),
          const SizedBox(height: 10),
          _buildSlotLegend(),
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
                color: context.appColors.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE7ECE9)),
              ),
              child: Text(
                'Pilih satu atau beberapa jam. Bisa pilih jam terpisah, misalnya 08:00 dan 10:00.',
                style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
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
        style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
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
        final isMaintenance = _isMaintenanceStatus;

        Color border;
        Color background;
        Color foreground;

        if (isMaintenance) {
          // Saat perbaikan: semua slot terlihat nonaktif/abu-abu.
          border = context.isDark ? const Color(0xFF3A4743) : const Color(0xFFD1D5DB);
          background = context.isDark ? const Color(0xFF1E2A27) : const Color(0xFFF3F4F6);
          foreground = context.isDark ? const Color(0xFF7B8A86) : const Color(0xFF9CA3AF);
        } else if (past) {
          border = const Color(0xFFD1D5DB);
          background = context.appColors.surfaceMuted;
          foreground = const Color(0xFF9CA3AF);
        } else if (booked) {
          border = const Color(0xFFDC2626);
          background = const Color(0xFFEF4444).withValues(alpha: 0.12);
          foreground = const Color(0xFF991B1B);
        } else if (selected) {
          border = AppColors.primary;
          background = AppColors.primary;
          foreground = Colors.white;
        } else {
          border = const Color(0xFF16A34A);
          background = context.appColors.surface;
          foreground = const Color(0xFF166534);
        }

        final isBookingBlocked = isMaintenance ||
            !_venue.isOperational ||
            _court.operationalStatus.toLowerCase() != 'beroperasi';

        return Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: BorderSide(color: border, width: selected ? 2.2 : 1),
          ),
          child: InkWell(
            onTap: booked || past || isBookingBlocked ? null : () => _toggleSlot(index),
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

  Widget _buildSlotLegend() {
    Widget item(Color bg, Color border, String label, {Color? textColor}) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: border),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: textColor ?? context.appColors.textSecondary),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 14,
      runSpacing: 8,
      children: [
        item(context.appColors.surface, const Color(0xFF16A34A), 'Tersedia'),
        item(AppColors.primary, AppColors.primary, 'Dipilih', textColor: context.appColors.textSecondary),
        item(const Color(0xFFFEE2E2), const Color(0xFFDC2626), 'Sudah Dibooking'),
        item(const Color(0xFFF3F4F6), const Color(0xFFD1D5DB), 'Jam Lewat'),
      ],
    );
  }

  String? _promoIneligibleReason(PromoModel promo) {
    final hasSelection = _selectedSlots.isNotEmpty;
    if (!hasSelection) return 'Pilih minimal satu jam terlebih dahulu.';
    if (promo.isQuotaExhausted) return 'Kuota promo sudah habis.';
    final base = _selectedTotalPrice;
    if (promo.minTransaction != null && base < promo.minTransaction!) {
      return 'Minimum transaksi ${_formatRupiah(promo.minTransaction!)}.';
    }
    if (promo.minHours != null && _selectedSlots.length < promo.minHours!) {
      return 'Minimum ${promo.minHours} jam.';
    }
    const dayNames = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
    final dayName = dayNames[_selectedDate.weekday - 1];
    if (promo.days.isNotEmpty && !promo.days.map((e) => e.toLowerCase()).contains(dayName.toLowerCase())) {
      return 'Tidak berlaku pada hari ini.';
    }
    final slots = _selectedSlotObjects.map((s) => s.startTime).toList()..sort();
    if (promo.startTime != null && promo.endTime != null && slots.isNotEmpty) {
      final first = slots.first;
      final lastEnd = _selectedSlotObjects.map((s) => s.endTime).toList()..sort();
      final last = lastEnd.isNotEmpty ? lastEnd.last : first;
      if (first.compareTo(promo.startTime!) < 0 || last.compareTo(promo.endTime!) > 0) {
        return 'Berlaku ${promo.startTime}-${promo.endTime}.';
      }
    }
    // Kandidat eligible dari backend jadi sumber kebenaran utama.
    final candidates = _promoQuote?.candidates ?? const [];
    if (candidates.isNotEmpty && !candidates.any((c) => c.promoId == promo.id)) {
      return 'Tidak memenuhi syarat untuk jadwal ini.';
    }
    return null;
  }

  Future<void> _openPromoPicker() async {
    final hasSelection = _selectedSlots.isNotEmpty;
    if (!hasSelection) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pilih minimal satu jam terlebih dahulu untuk memakai promo.')));
      return;
    }
    if (_promos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Venue ini belum memiliki promo aktif.')));
      return;
    }

    // Pastikan quote kandidat terbaru tersedia.
    await _refreshQuote();
    if (!mounted) return;

    final candidates = _promoQuote?.candidates ?? const [];
    final bestId = candidates.isNotEmpty ? candidates.first.promoId : null;

    final picked = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: context.appColors.border, borderRadius: BorderRadius.circular(99)))),
                SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: Text('Pilih Promo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: context.appColors.textPrimary))),
                    if (_selectedPromoId != null)
                      TextButton(
                        onPressed: () => Navigator.pop(context, -1),
                        child: Text('Hapus Promo'),
                      ),
                  ],
                ),
                SizedBox(height: 4),
                Text('Pilih satu promo, lalu konfirmasi dengan tombol Gunakan. Harga hanya berubah setelah promo diterapkan.', style: TextStyle(fontSize: 12, color: context.appColors.textSecondary)),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _promos.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final promo = _promos[index];
                      final reason = _promoIneligibleReason(promo);
                      final eligible = reason == null;
                      final reasonText = reason ?? 'Promo tidak memenuhi syarat untuk jadwal ini.';
                      final isBest = eligible && promo.id == bestId;
                      final isSelected = promo.id == _selectedPromoId;
                      PromoCandidateModel? candidate;
                      for (final c in candidates) {
                        if (c.promoId == promo.id) { candidate = c; break; }
                      }
                      return Container(
                        padding: EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: eligible ? Color(0xFFF6FCF8) : Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: isSelected ? AppColors.primary : (eligible ? Color(0xFFBFE5CB) : Color(0xFFE5E7EB)), width: isSelected ? 1.6 : 1),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Container(
                              width: 52, height: 52,
                              decoration: BoxDecoration(color: eligible ? Color(0xFFE7F7EC) : Color(0xFFE5E7EB), borderRadius: BorderRadius.circular(12)),
                              child: Icon(Icons.confirmation_number_outlined, color: eligible ? AppColors.primary : Colors.grey),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text(promo.name, style: TextStyle(fontWeight: FontWeight.w800, color: context.appColors.textPrimary))),
                                  if (isBest)
                                    Container(
                                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(color: const Color(0xFFF59E0B).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
                                      child: Text('Paling Untung', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                                    ),
                                ]),
                                SizedBox(height: 2),
                                Text(promo.venueName?.isNotEmpty == true ? promo.venueName! : 'ARENASPORTS', style: TextStyle(fontSize: 11, color: context.appColors.textSecondary)),
                                SizedBox(height: 6),
                                Wrap(spacing: 6, runSpacing: 6, children: [
                                  _promoChip(promo.valueLabel ?? promo.typeLabel ?? 'Promo', eligible ? AppColors.primary : Colors.grey),
                                  if (promo.minTransaction != null && promo.minTransaction! > 0)
                                    _promoChip('Min. ${_formatRupiah(promo.minTransaction!)}', Colors.blueGrey),
                                  if (promo.maxDiscount != null && promo.maxDiscount! > 0)
                                    _promoChip('Maks. ${_formatRupiah(promo.maxDiscount!)}', Colors.blueGrey),
                                ]),
                              ]),
                            ),
                          ]),
                          SizedBox(height: 8),
                          Text('Berlaku: ${promo.periodLabel ?? '-'}', style: TextStyle(fontSize: 11, color: context.appColors.textSecondary)),
                          if ((promo.timeLabel ?? '').isNotEmpty)
                            Text('Jam: ${promo.timeLabel}', style: TextStyle(fontSize: 11, color: context.appColors.textSecondary)),
                          if ((promo.terms ?? '').isNotEmpty)
                            Padding(padding: EdgeInsets.only(top: 4), child: Text(promo.terms!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: context.appColors.textSecondary))),
                          if (candidate != null && candidate.discount > 0)
                            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Estimasi hemat: ${_formatRupiah(candidate.discount)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF166534)))),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(
                              child: Text(
                                eligible ? (isSelected ? 'Sedang dipakai' : 'Bisa digunakan') : 'Tidak memenuhi syarat',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: eligible ? const Color(0xFF166534) : const Color(0xFFB91C1C)),
                              ),
                            ),
                            ElevatedButton(
                              onPressed: eligible ? () => Navigator.pop(context, promo.id) : null,
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white, disabledBackgroundColor: context.appColors.border, disabledForegroundColor: context.appColors.textSecondary, elevation: 0, padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                              child: Text(isSelected ? 'Pakai Lagi' : 'Gunakan'),
                            ),
                          ]),
                          if (!eligible)
                            Padding(padding: const EdgeInsets.only(top: 6), child: Text(reasonText, style: const TextStyle(fontSize: 11, color: Color(0xFFB91C1C)))),
                        ]),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (picked == null || !mounted) return;
    if (picked == -1) {
      setState(() {
        _selectedPromoId = null;
        _promoQuote = null;
      });
      await _refreshQuote();
      return;
    }
    setState(() {
      _selectedPromoId = picked;
      _selectedVoucherId = null;
      _discountTab = 'promo';
    });
    await _refreshQuote();
  }

  Widget _promoChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(999), border: Border.all(color: color.withValues(alpha: 0.20))),
      child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
    );
  }

  Future<void> _openVoucherPicker() async {
    final hasSelection = _selectedSlots.isNotEmpty;
    if (!hasSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih minimal satu jam terlebih dahulu untuk memakai voucher.')),
      );
      return;
    }
    if (_loadingVouchers) return;
    if (_discountVouchers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum ada voucher reward yang bisa dipakai untuk venue ini.')),
      );
      return;
    }

    final picked = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.appColors.border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Pilih Voucher Reward',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (_selectedVoucherId != null)
                      TextButton(
                        onPressed: () => Navigator.pop(context, -1),
                        child: const Text('Hapus Voucher'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Pilih satu voucher reward. Promo dan voucher tidak dapat digabung.',
                  style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _discountVouchers.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        final selected = _selectedVoucherId == null;
                        return InkWell(
                          onTap: () => Navigator.pop(context, -1),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: context.appColors.surfaceMuted,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selected ? AppColors.primary : context.appColors.border,
                                width: selected ? 1.6 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: context.appColors.surface,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(Icons.money_off_outlined, color: context.appColors.textSecondary),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Tanpa voucher', style: TextStyle(fontWeight: FontWeight.w700, color: context.appColors.textPrimary)),
                                      const SizedBox(height: 2),
                                      Text('Gunakan harga normal', style: TextStyle(fontSize: 12, color: context.appColors.textSecondary)),
                                    ],
                                  ),
                                ),
                                if (selected)
                                  const Icon(Icons.check_circle, color: AppColors.primary),
                              ],
                            ),
                          ),
                        );
                      }

                      final v = Map<String, dynamic>.from(_discountVouchers[index - 1]);
                      final id = (v['id'] as num?)?.toInt();
                      final title = (v['reward_title'] ?? v['reward']?['title'] ?? 'Voucher Reward').toString();
                      final percent = _readDiscountPercent(v);
                      final venue = (v['venue'] ?? 'ARENASPORTS').toString();
                      final isGlobal = (v['venue_id'] == null || (v['venue_id'] as num?)?.toInt() == 0);
                      final source = isGlobal ? 'Global ARENASPORTS' : 'Venue: $venue';
                      final selected = id != null && id == _selectedVoucherId;
                      final discountEstimate = percent > 0 ? ((_selectedTotalPrice * percent) / 100).round() : 0;

                      return InkWell(
                        onTap: id == null ? null : () => Navigator.pop(context, id),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: selected ? const Color(0xFFF0FBF4) : const Color(0xFFF6FCF8),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? AppColors.primary : const Color(0xFFBFE5CB),
                              width: selected ? 1.6 : 1,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE7F7EC),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(Icons.confirmation_number_outlined, color: AppColors.primary),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        _promoChip(percent > 0 ? 'Diskon $percent%' : 'Voucher Diskon', const Color(0xFF166534)),
                                        _promoChip(source, isGlobal ? const Color(0xFF1D4ED8) : const Color(0xFF92400E)),
                                      ],
                                    ),
                                    if (discountEstimate > 0) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        'Estimasi hemat: ${_formatRupiah(discountEstimate)}',
                                        style: const TextStyle(fontSize: 12, color: Color(0xFF166534), fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                selected ? Icons.check_circle : Icons.circle_outlined,
                                color: selected ? AppColors.primary : const Color(0xFF9CA3AF),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || picked == null) return;
    if (picked == -1) {
      setState(() => _selectedVoucherId = null);
      return;
    }
    setState(() {
      _selectedVoucherId = picked;
      _selectedPromoId = null;
      _promoQuote = null;
    });
  }

  Widget _buildPromoSelector() {
    final hasSelection = _selectedSlots.isNotEmpty;
    final canUseDiscount = hasSelection; // backend mendukung 1 checkout multi-slot (termasuk non-berurutan)
    final selected = _selectedPromo();
    PromoCandidateModel? selectedCandidate;
    for (final c in _promoQuote?.candidates ?? const <PromoCandidateModel>[]) {
      if (c.promoId == _selectedPromoId) { selectedCandidate = c; break; }
    }
    final showPromoArea = _promos.isNotEmpty || _selectedPromoId != null;

    Map<String, dynamic>? selectedVoucher;
    if (_selectedVoucherId != null) {
      for (final v in _discountVouchers) {
        if ((v['id'] as num?)?.toInt() == _selectedVoucherId) { selectedVoucher = v; break; }
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.appColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Promo & Voucher', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 4),
          Text(
            canUseDiscount
                ? 'Pilih salah satu. Promo dan voucher tidak dapat digabung.'
                : 'Pilih minimal satu jam terlebih dahulu untuk memakai promo/voucher.',
            style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _discountTabButton('promo', 'Promo Venue')),
            const SizedBox(width: 8),
            Expanded(child: _discountTabButton('voucher', 'Voucher Reward')),
          ]),
          SizedBox(height: 12),
          if (_discountTab == 'promo') ...[
            Row(
              children: [
                Expanded(child: Text('Promo Venue', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                if (_selectedPromoId != null)
                  TextButton(onPressed: () async { setState(() { _selectedPromoId = null; _promoQuote = null; }); await _refreshQuote(); }, child: Text('Hapus')),
              ],
            ),
            InkWell(
              onTap: (!canUseDiscount || !showPromoArea) ? null : _openPromoPicker,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: canUseDiscount && showPromoArea ? Color(0xFFF6FCF8) : Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _selectedPromoId != null ? Color(0xFF86CFA0) : Color(0xFFE5E7EB)),
                ),
                child: Row(children: [
                  Container(width: 42, height: 42, decoration: BoxDecoration(color: Color(0xFFE7F7EC), borderRadius: BorderRadius.circular(10)), child: Icon(Icons.local_offer_outlined, color: AppColors.primary)),
                  SizedBox(width: 10),
                  Expanded(
                    child: !showPromoArea
                        ? Text('Belum ada promo aktif untuk venue ini.', style: TextStyle(fontSize: 12, color: context.appColors.textSecondary))
                        : _selectedPromoId == null
                            ? Text('Pilih promo venue', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.appColors.textPrimary))
                            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(selected?.name ?? _selectedPromoName() ?? 'Promo dipilih', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.appColors.textPrimary)),
                                SizedBox(height: 2),
                                Text(
                                  selectedCandidate?.label ?? _promoQuote?.label ?? selected?.valueLabel ?? 'Promo diterapkan setelah dikonfirmasi.',
                                  style: TextStyle(fontSize: 11, color: Color(0xFF166534)),
                                ),
                              ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: canUseDiscount && showPromoArea ? AppColors.primary : Colors.grey),
                ]),
              ),
            ),
          ] else ...[
            Row(
              children: [
                Expanded(child: Text('Voucher Reward', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                if (_selectedVoucherId != null)
                  TextButton(onPressed: () { setState(() => _selectedVoucherId = null); }, child: const Text('Hapus')),
              ],
            ),
            if (_loadingVouchers)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
              )
            else
              InkWell(
                onTap: (!canUseDiscount || _discountVouchers.isEmpty) ? null : _openVoucherPicker,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: canUseDiscount && _discountVouchers.isNotEmpty ? const Color(0xFFF6FCF8) : const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _selectedVoucherId != null ? const Color(0xFF86CFA0) : const Color(0xFFE5E7EB)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(color: const Color(0xFFE7F7EC), borderRadius: BorderRadius.circular(10)),
                        child: const Icon(Icons.confirmation_number_outlined, color: AppColors.primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _discountVouchers.isEmpty
                            ? Text(
                                'Belum ada voucher reward yang bisa dipakai untuk venue ini.',
                                style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
                              )
                            : _selectedVoucherId == null
                                ? Text(
                                    'Pilih voucher reward',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.appColors.textPrimary),
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (selectedVoucher?['reward_title'] ?? selectedVoucher?['reward']?['title'] ?? 'Voucher reward').toString(),
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.appColors.textPrimary),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        () {
                                          final percent = selectedVoucher == null ? 0 : _readDiscountPercent(selectedVoucher);
                                          final venue = (selectedVoucher?['venue'] ?? 'ARENASPORTS').toString();
                                          final isGlobal = selectedVoucher?['venue_id'] == null || (selectedVoucher?['venue_id'] as num?)?.toInt() == 0;
                                          final source = isGlobal ? 'Global ARENASPORTS' : 'Venue: $venue';
                                          final discountLabel = percent > 0 ? 'Diskon $percent%' : 'Voucher diskon';
                                          return '$discountLabel Ã¢â‚¬Â¢ $source';
                                        }(),
                                        style: const TextStyle(fontSize: 11, color: Color(0xFF166534)),
                                      ),
                                    ],
                                  ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: canUseDiscount && _discountVouchers.isNotEmpty ? AppColors.primary : Colors.grey,
                      ),
                    ],
                  ),
                ),
              ),
            if (_selectedVoucherId != null) ...[
              const SizedBox(height: 8),
              Text(
                _voucherDiscountAmount > 0
                    ? 'Estimasi potongan langsung ditampilkan. Potongan final tetap divalidasi server saat booking dibuat.'
                    : 'Voucher dipilih. Potongan final divalidasi server saat booking dibuat.',
                style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _discountTabButton(String value, String label) {
    final selected = _discountTab == value;
    return InkWell(
      onTap: () {
        setState(() {
          _discountTab = value;
          if (value == 'promo') {
            _selectedVoucherId = null;
          } else {
            _selectedPromoId = null;
            _promoQuote = null;
          }
        });
        if (value == 'promo') _refreshQuote();
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Color(0xFFF3F6F4),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? AppColors.primary : Color(0xFFE5E7EB)),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: selected ? Colors.white : context.appColors.textPrimary),
        ),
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
        gradient: LinearGradient(colors: [context.appColors.lightGreen, context.appColors.surfaceMuted]),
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
            _summaryRow('Catatan slot', 'Slot tidak berurutan (1 checkout)'),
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
                  style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
                ),
              ),
          ],
          if (_selectedVoucherId != null && _selectedPromoId == null) ...[
            if (_voucherDiscountAmount > 0) ...[
              const SizedBox(height: 8),
              _summaryRow('Harga normal', _formatRupiah(_selectedTotalPrice)),
              const SizedBox(height: 8),
              _summaryRow(
                'Diskon voucher${_selectedVoucherPercent > 0 ? ' ($_selectedVoucherPercent%)' : ''}',
                '-${_formatRupiah(_voucherDiscountAmount)}',
                valueColor: const Color(0xFFDC2626),
              ),
            ] else ...[
              const SizedBox(height: 8),
              _summaryRow(
                'Voucher reward',
                _selectedVoucherPercent > 0 ? 'Diskon $_selectedVoucherPercent%' : 'Dipilih',
                valueColor: const Color(0xFF166534),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Potongan voucher divalidasi server saat booking dibuat.',
              style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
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
                'Slot yang dipilih tidak berurutan. Slot akan diproses dalam 1 checkout (promo/voucher tetap bisa dipakai jika memenuhi syarat).',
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
            style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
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
              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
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
                        color: context.appColors.textSecondary,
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
        color: context.appColors.surface,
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
                  style: TextStyle(
                    color: context.appColors.surface,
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
                style: TextStyle(fontSize: 10, color: context.appColors.textSecondary),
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
                color: context.appColors.lightGreen,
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
    final isVenueOperational = _venue.isOperational;
    final isCourtOperational = _court.operationalStatus.toLowerCase() == 'beroperasi';
    final isMaintenance = const {'perbaikan', 'perawatan', 'maintenance'}
        .contains(_court.operationalStatus.toLowerCase());
    final isBookingBlocked = !isVenueOperational || !isCourtOperational || isMaintenance;
    final ready = _selectedSlots.isNotEmpty && _court.canBeBooked && !isBookingBlocked;
    final total = _displayTotalPrice;
    final original = _displayOriginalPrice;
    final hasDiscount = _promoQuote != null && _promoQuote!.discount > 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: context.appColors.surface,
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
                    style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (ready && hasDiscount)
                    Text(
                      _formatRupiah(original),
                      style: TextStyle(fontSize: 11, color: context.appColors.textSecondary, decoration: TextDecoration.lineThrough),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      ready ? _formatRupiah(total) : _formatRupiah(0),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _green,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 44,
              child: ElevatedButton(
                onPressed: ready ? _continueToCheckout : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: isDark ? const Color(0xFF3A4A41) : const Color(0xFFCBD5D0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  elevation: 0,
                ),
                child: Text(
                  isMaintenance
                      ? 'Sedang Perbaikan'
                      : (!isVenueOperational
                          ? 'Venue Tutup'
                          : (!isCourtOperational ? 'Tidak Beroperasi' : 'Lanjut Booking')),
                  style: const TextStyle(fontWeight: FontWeight.bold),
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
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.appColors.border),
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
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: context.appColors.textPrimary,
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
        color: context.appColors.isDark ? context.appColors.surfaceMuted : context.appColors.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.appColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: context.appColors.textSecondary),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: context.appColors.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _chip(
    String text, {
    Color background = AppColors.lightGreen,
    Color foreground = AppColors.primary,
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


