import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

import '../services/api_service.dart';
import '../services/push_notification_service.dart';
import '../utils/auth_guard.dart';
import '../widgets/app_ui.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/top_banner.dart';
import 'payment_screen.dart';

class CheckoutScreen extends StatefulWidget {
  final int lapanganId;
  final String namaLapangan;
  final int? venueId;
  final String tanggal;
  final String jam;
  final String jamMulai;
  final int durasiJam;
  final List<String> selectedSlots; // dukung slot non-berurutan (1 checkout)
  final String harga;
  final int? originalTotal;
  final int? discountAmount;
  final int? totalPrice;
  final Object? promoId; // null | 'auto' | int
  final String? promoLabel;
  final int bonusHours;
  final List<Map<String, String>> bonusSlots;
  final String? selectedPromoName;
  final int? discountVoucherId;

  const CheckoutScreen({
    super.key,
    required this.lapanganId,
    required this.namaLapangan,
    this.venueId,
    required this.tanggal,
    required this.jam,
    required this.jamMulai,
    required this.durasiJam,
    this.selectedSlots = const [],
    required this.harga,
    this.originalTotal,
    this.discountAmount,
    this.totalPrice,
    this.promoId,
    this.promoLabel,
    this.bonusHours = 0,
    this.bonusSlots = const [],
    this.selectedPromoName,
    this.discountVoucherId,
  });

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  bool _isLoading = false;

  // 'Midtrans' = pembayaran online via Midtrans, 'Cash' = bayar di tempat.
  String paymentMethod = 'Midtrans';
  List<Map<String, dynamic>> _discountVouchers = const [];
  int? _selectedVoucherId;
  bool _loadingVouchers = true;
  Object? _promoId;
  String _discountTab = 'promo'; // 'promo' | 'voucher'

  @override
  void initState() {
    super.initState();
    _promoId = widget.promoId;
    _selectedVoucherId = widget.discountVoucherId;
    _discountTab = widget.discountVoucherId != null
        ? 'voucher'
        : (widget.promoId != null ? 'promo' : 'voucher');
    _loadDiscountVouchers();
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
        final venueOk = isGlobal || (widget.venueId != null && venueId == widget.venueId);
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

  int get _originalTotal {
    if (widget.originalTotal != null) return widget.originalTotal!;
    final digits = widget.harga.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digits) ?? 0;
  }

  Map<String, dynamic>? get _selectedVoucher {
    if (_selectedVoucherId == null) return null;
    for (final v in _discountVouchers) {
      final id = (v['id'] as num?)?.toInt();
      if (id == _selectedVoucherId) return v;
    }
    return null;
  }

  int _readDiscountPercent(Map<String, dynamic> v) {
    final reward = v['reward'] is Map ? Map<String, dynamic>.from(v['reward'] as Map) : const <String, dynamic>{};
    final raw = v['discount_percent'] ??
        v['discountPercent'] ??
        reward['discount_percent'] ??
        reward['discountPercent'] ??
        reward['percent'];
    final percent = (raw as num?)?.toInt() ?? int.tryParse('${raw ?? ''}') ?? 0;
    return percent.clamp(0, 100);
  }

  int get _voucherDiscountPercent {
    final v = _selectedVoucher;
    if (v == null) return 0;
    return _readDiscountPercent(v);
  }

  // Diskon promo berasal dari hasil quote backend (dikirim dari detail).
  int get _promoDiscountAmount => (_promoId != null) ? (widget.discountAmount ?? 0) : 0;

  // Estimasi diskon voucher untuk tampilan (validasi final tetap di backend).
  int get _voucherDiscountAmount {
    if (!_hasVoucher) return 0;
    final percent = _voucherDiscountPercent;
    if (percent <= 0) return 0;
    final discount = ((_originalTotal * percent) / 100).round();
    if (discount < 0) return 0;
    if (discount > _originalTotal) return _originalTotal;
    return discount;
  }

  int get _displayDiscountAmount {
    if (_hasPromo) return _promoDiscountAmount;
    if (_hasVoucher) return _voucherDiscountAmount;
    return 0;
  }

  int get _displayTotal {
    if (_hasPromo && widget.totalPrice != null) return widget.totalPrice!;
    if (_hasVoucher) {
      final total = _originalTotal - _voucherDiscountAmount;
      return total < 0 ? 0 : total;
    }
    return _originalTotal;
  }

  bool get _hasPromo => _promoId != null;
  bool get _hasVoucher => _selectedVoucherId != null;

  String _formatRupiah(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final pos = s.length - i;
      buf.write(s[i]);
      if (pos > 1 && pos % 3 == 1) buf.write('.');
    }
    return 'Rp $buf';
  }

  String get _jamTampil => widget.jam
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .join(', ');

  int get _durasiJam => widget.durasiJam;

  Future<void> _handlePayment() async {
    if (_isLoading) return;
    if (!await requireAuthenticatedUser(context) || !mounted) return;
    setState(() => _isLoading = true);

    try {
      final creation = await ApiService.instance.createBooking(
        courtId: widget.lapanganId,
        date: widget.tanggal,
        startTime: widget.jamMulai,
        hours: widget.durasiJam,
        selectedSlots: widget.selectedSlots.isNotEmpty ? widget.selectedSlots : null,
        paymentMethod: paymentMethod,
        discountVoucherId: _hasPromo ? null : _selectedVoucherId,
        promoId: _hasPromo ? _promoId : null,
      );

      if (!mounted) return;
      final booking = creation.booking;

      if (creation.requiresPayment && booking.paymentMethod.toLowerCase() == 'midtrans') {
        final snap = await ApiService.instance.checkoutBooking(booking.id);
        if (!mounted) return;

        final paid = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => PaymentScreen(
              paymentId: snap.paymentId,
              paymentUrl: snap.redirectUrl,
              orderId: snap.orderId,
              totalPrice: booking.totalPrice.toDouble(),
              venueName: widget.namaLapangan,
              date: widget.tanggal,
              time: widget.jam,
            ),
          ),
        );

        if (!mounted) return;
        if (paid == true) {
          PushNotificationService.showLocalNotification(
            title: 'Pembayaran Berhasil',
            body: '${widget.namaLapangan}\n${widget.tanggal}\n${widget.jam}',
          );
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => PaymentSuccessScreen(
                venueName: widget.namaLapangan,
                date: widget.tanggal,
                time: widget.jam,
                totalPrice: booking.totalPrice.toDouble(),
              ),
            ),
            (route) => false,
          );
        } else {
          _showSnackBar(
            'Booking dibuat. Selesaikan pembayaran Midtrans dari riwayat booking.',
            Colors.orange,
          );
          _goToHistory();
        }
        return;
      }

      final isCash = booking.paymentMethod.toLowerCase() == 'cash';
      final isVoucher = booking.paymentMethod.toLowerCase() == 'voucher';
      final detail = '${widget.namaLapangan}\n${widget.tanggal}\n${widget.jam}';
      try {
        await ApiService.instance.profile();
      } catch (_) {}
      if (!mounted) return;
      showTopBanner(
        context,
        title: (isCash || isVoucher) ? 'Booking Berhasil' : 'Booking Dibuat',
        message: isCash
            ? '\nBayar di tempat saat datang ke venue.'
            : isVoucher
                ? '\nVoucher diskon berhasil digunakan.'
                : detail,
        icon: Icons.check_circle_rounded,
      );
      PushNotificationService.showLocalNotification(
        title: (isCash || isVoucher) ? 'Booking Berhasil' : 'Booking Dibuat',
        body: detail,
      );
      _goToHistory();
    } catch (e) {
      if (mounted) _showSnackBar('Booking gagal: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _goToHistory() {
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
  }

  void _cancelCheckout() {
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _showSnackBar(String message, Color color) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: ArenaAppBar(
        title: 'Konfirmasi Pesanan',
        centerTitle: false,
      ),
      body: ArenaRefreshIndicator(
        onRefresh: _loadDiscountVouchers,
        child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // --- Ringkasan Pesanan ---
            _sectionTitle("Ringkasan Pesanan", Icons.receipt_long_outlined),
            SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: context.appColors.surface,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _summaryRow(
                    Icons.sports_soccer_outlined,
                    "Lapangan",
                    widget.namaLapangan,
                  ),
                  _divider(),
                  _summaryRow(
                    Icons.calendar_today_outlined,
                    "Tanggal",
                    widget.tanggal,
                  ),
                  _divider(),
                  _summaryRow(Icons.access_time_outlined, "Jam", _jamTampil),
                  _divider(),
                  _summaryRow(
                    Icons.timelapse_outlined,
                    "Durasi",
                    "$_durasiJam jam",
                  ),
                  if (_hasPromo && widget.bonusHours > 0) ...[
                    _divider(),
                    _summaryRow(Icons.add_alarm_outlined, "Bonus Promo", "Gratis +${widget.bonusHours} jam"),
                  ],
                  if (_displayDiscountAmount > 0) ...[
                    _divider(),
                    _summaryRow(Icons.sell_outlined, "Harga Awal", _formatRupiah(_originalTotal)),
                    _divider(),
                    _summaryRow(
                      Icons.local_offer_outlined,
                      _hasVoucher ? "Potongan Voucher" : "Potongan Promo",
                      "-${_formatRupiah(_displayDiscountAmount)}",
                    ),
                  ],
                  _divider(),
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: context.appColors.lightGreen,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.payments_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            "Total Pembayaran",
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: context.appColors.textPrimary,
                            ),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (_displayDiscountAmount > 0)
                              Text(
                                _formatRupiah(_originalTotal),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.appColors.textSecondary,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            Text(
                              _formatRupiah(_displayTotal),
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                            if (_hasVoucher && !_hasPromo)
                              Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Text(
                                  _voucherDiscountAmount > 0
                                      ? 'Estimasi diskon, validasi akhir oleh server'
                                      : 'Voucher dipilih (diskon divalidasi server)',
                                  style: TextStyle(fontSize: 10.5, color: context.appColors.textSecondary),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 24),

            _sectionTitle('Promo & Voucher', Icons.local_offer_outlined),
            SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.appColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.appColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _discountTabChip('promo', 'Promo Venue'),
                      SizedBox(width: 8),
                      _discountTabChip('voucher', 'Voucher Reward'),
                    ],
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Pilih salah satu. Promo dan voucher tidak dapat digabung.',
                    style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
                  ),
                  SizedBox(height: 12),
                  if (_discountTab == 'promo') ...[
                    if (_hasPromo)
                      _discountInfoCard(
                        badge: 'Promo Venue',
                        badgeColor: const Color(0xFF166534),
                        badgeBg: const Color(0xFFE7F6EC),
                        title: widget.selectedPromoName ?? 'Promo dipilih',
                        subtitle: (widget.promoLabel ?? '').trim().isNotEmpty
                            ? widget.promoLabel!
                            : 'Promo dari venue untuk jadwal ini.',
                        valueText: _promoDiscountAmount > 0
                            ? '-${_formatRupiah(_promoDiscountAmount)}'
                            : (widget.bonusHours > 0 ? '+${widget.bonusHours} jam' : null),
                        note: widget.bonusHours > 0
                            ? 'Bonus: Gratis +${widget.bonusHours} jam (dari perhitungan server).'
                            : 'Diskon dihitung dan divalidasi oleh server.',
                        onRemove: () => setState(() => _promoId = null),
                        removeLabel: 'Hapus promo',
                      )
                    else
                      _discountEmptyCard(
                        icon: Icons.local_offer_outlined,
                        title: 'Belum ada promo dipilih',
                        subtitle:
                            'Pilih promo dari halaman detail lapangan sebelum checkout.',
                      ),
                  ] else ...[
                    if (_loadingVouchers)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Center(
                          child: CircularProgressIndicator(color: AppColors.primary),
                        ),
                      )
                    else if (_discountVouchers.isEmpty)
                      _discountEmptyCard(
                        icon: Icons.confirmation_number_outlined,
                        title: 'Belum ada voucher reward',
                        subtitle:
                            'Voucher reward yang berlaku untuk venue ini akan muncul di sini.',
                      )
                    else ...[
                      _discountChoiceCard(
                        selected: _selectedVoucherId == null,
                        badge: 'Reward',
                        badgeColor: const Color(0xFF9A6700),
                        badgeBg: const Color(0xFFFFF4DB),
                        title: 'Tanpa voucher reward',
                        subtitle: 'Gunakan harga normal tanpa voucher poin.',
                        valueText: null,
                        onTap: () => setState(() {
                          _selectedVoucherId = null;
                        }),
                      ),
                      const SizedBox(height: 8),
                      ..._discountVouchers.map((v) {
                        final id = (v['id'] as num?)?.toInt();
                        final title = (v['reward_title'] ??
                                v['reward']?['title'] ??
                                'Voucher')
                            .toString();
                        final percent = _readDiscountPercent(Map<String, dynamic>.from(v));
                        final venue = (v['venue'] ?? 'ARENASPORTS').toString();
                        final isGlobal = (v['venue_id'] == null ||
                            (v['venue_id'] as num?)?.toInt() == 0);
                        final source = isGlobal ? 'Global ARENASPORTS' : 'Venue: $venue';
                        final selected = id != null && _selectedVoucherId == id;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _discountChoiceCard(
                            selected: selected,
                            badge: 'Voucher Reward',
                            badgeColor: const Color(0xFF9A6700),
                            badgeBg: const Color(0xFFFFF4DB),
                            title: title,
                            subtitle: source,
                            valueText: percent > 0 ? '$percent%' : null,
                            onTap: () => setState(() {
                              _selectedVoucherId = id;
                              if (id != null) _promoId = null;
                            }),
                          ),
                        );
                      }),
                      if (_hasVoucher) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Voucher dipilih. Potongan akhir dihitung dan divalidasi oleh server saat booking dikonfirmasi.',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.appColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // --- Metode Pembayaran ---
            _sectionTitle(
              "Metode Pembayaran",
              Icons.account_balance_wallet_outlined,
            ),
            SizedBox(height: 12),
            _paymentOption(
              value: 'Midtrans',
              title: 'Midtrans',
              subtitle: 'Pembayaran online (QRIS, transfer, e-wallet)',
              icon: Icons.credit_card_rounded,
              accent: Color(0xFF2563EB),
            ),
            SizedBox(height: 10),
            _paymentOption(
              value: 'Cash',
              title: 'Bayar di Tempat',
              subtitle: 'Bayar langsung saat datang ke venue',
              icon: Icons.storefront_outlined,
              accent: AppColors.primary,
            ),

            SizedBox(height: 16),

            // --- Catatan keamanan ---
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.appColors.lightGreen,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Transaksi aman dan terenkripsi. Booking berstatus Menunggu "
                      "sampai pembayaran dikonfirmasi admin venue.",
                      style: TextStyle(
                        fontSize: 12,
                        color: context.appColors.textPrimary,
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
      ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 12),
        decoration: BoxDecoration(
          color: context.appColors.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _isLoading ? null : _handlePayment,
                  icon: _isLoading
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: context.appColors.surface,
                            strokeWidth: 2,
                          ),
                        )
                      : Icon(
                          paymentMethod == 'Midtrans'
                              ? Icons.credit_card_rounded
                              : Icons.storefront_outlined,
                          size: 20,
                        ),
                  label: Text(
                    _isLoading
                        ? 'Memproses...'
                        : (paymentMethod == 'Midtrans'
                              ? 'Lanjut ke Pembayaran'
                              : 'Konfirmasi Booking'),
                    style: TextStyle(
                      color: context.appColors.surface,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: context.appColors.border,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isLoading ? null : _cancelCheckout,
                  icon: const Icon(
                    Icons.cancel_outlined,
                    size: 18,
                    color: Colors.redAccent,
                  ),
                  label: const Text(
                    'Batalkan Pembayaran',
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.redAccent, width: 1.6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _discountTabChip(String value, String label) {
    final selected = _discountTab == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() {
          _discountTab = value;
          if (value == 'promo') {
            _selectedVoucherId = null;
          } else {
            _promoId = null;
          }
        }),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : context.appColors.surfaceMuted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AppColors.primary : context.appColors.border),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : context.appColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.primary),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: context.appColors.textPrimary,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _divider() => Divider(height: 1, color: Color(0xFFEEF2EF));

  Widget _summaryRow(IconData icon, String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: context.appColors.lightGreen,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: AppColors.primary),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
                ),
                SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.appColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _discountEmptyCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.appColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: context.appColors.lightGreen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primary, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: context.appColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.appColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _discountInfoCard({
    required String badge,
    required Color badgeColor,
    required Color badgeBg,
    required String title,
    required String subtitle,
    String? valueText,
    String? note,
    required VoidCallback onRemove,
    required String removeLabel,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE7ECE9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: context.appColors.lightGreen,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
              const Spacer(),
              if (valueText != null)
                Text(
                  valueText,
                  style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: context.appColors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
          ),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(
              note,
              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onRemove,
              child: Text(removeLabel),
            ),
          ),
        ],
      ),
    );
  }

  Widget _discountChoiceCard({
    required bool selected,
    required String badge,
    required Color badgeColor,
    required Color badgeBg,
    required String title,
    required String subtitle,
    required String? valueText,
    required VoidCallback onTap,
  }) {
    final borderColor = selected ? AppColors.primary : const Color(0xFFE7ECE9);
    final bg = selected ? context.appColors.lightGreen.withValues(alpha: 0.35) : Colors.white;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: selected ? 1.4 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: context.appColors.lightGreen,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (valueText != null)
                    Text(
                      'Diskon $valueText',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: context.appColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primary : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.primary),
                  ),
                  child: Text(
                    selected ? 'Dipakai' : 'Pakai',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _paymentOption({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accent,
  }) {
    final selected = paymentMethod == value;
    return InkWell(
      onTap: () => setState(() => paymentMethod = value),
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: Duration(milliseconds: 180),
        padding: EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.05) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : context.appColors.border,
            width: selected ? 1.6 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: accent, size: 22),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: context.appColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.appColors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 8),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? accent : context.appColors.textSecondary,
                  width: 2,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

