import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

import '../services/api_service.dart';
import '../services/push_notification_service.dart';
import '../utils/auth_guard.dart';
import '../constants/reward_rules.dart';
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
  final String harga;
  final int? originalTotal;
  final int? discountAmount;
  final int? totalPrice;
  final Object? promoId; // null | 'auto' | int
  final String? promoLabel;
  final int bonusHours;
  final List<Map<String, String>> bonusSlots;
  final String? selectedPromoName;

  const CheckoutScreen({
    super.key,
    required this.lapanganId,
    required this.namaLapangan,
    this.venueId,
    required this.tanggal,
    required this.jam,
    required this.jamMulai,
    required this.durasiJam,
    required this.harga,
    this.originalTotal,
    this.discountAmount,
    this.totalPrice,
    this.promoId,
    this.promoLabel,
    this.bonusHours = 0,
    this.bonusSlots = const [],
    this.selectedPromoName,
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

  @override
  void initState() {
    super.initState();
    _promoId = widget.promoId;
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
      if ((v['id'] as num?)?.toInt() == _selectedVoucherId) return v;
    }
    return null;
  }

  int get _discountAmount {
    if (_promoId != null) return widget.discountAmount ?? 0;
    final v = _selectedVoucher;
    if (v == null) return 0;
    final percent = (v['discount_percent'] as num?)?.toInt() ?? 0;
    if (percent <= 0) return 0;
    return (_originalTotal * percent / 100).floor();
  }

  int get _finalTotal {
    if (_promoId != null && widget.totalPrice != null) return widget.totalPrice!;
    final total = _originalTotal - _discountAmount;
    return total < 0 ? 0 : total;
  }

  bool get _hasPromo => _promoId != null;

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
      backgroundColor: AppColors.background,
      appBar: const ArenaAppBar(
        title: 'Konfirmasi Pesanan',
        centerTitle: false,
      ),
      body: ArenaRefreshIndicator(
        onRefresh: _loadDiscountVouchers,
        child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // --- Ringkasan Pesanan ---
            _sectionTitle("Ringkasan Pesanan", Icons.receipt_long_outlined),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surface,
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
                  _divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.lightGreen,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.payments_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            "Total Pembayaran",
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (_discountAmount > 0)
                              Text(
                                _formatRupiah(_originalTotal),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            Text(
                              _formatRupiah(_finalTotal),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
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

            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.lightGreen,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFBFE5CB)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.stars_rounded, color: AppColors.primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Anda akan mendapatkan +${RewardRules.kBookingRewardPoints} Poin dari transaksi booking ini setelah pembayaran berhasil.',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF166534), fontWeight: FontWeight.w600, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            if (_hasPromo) ...[
              _sectionTitle('Promo Dipakai', Icons.local_offer_outlined),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FAF3),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFBFE5CB)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.selectedPromoName ?? 'Promo', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                  if ((widget.promoLabel ?? '').isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 4), child: Text(widget.promoLabel!, style: const TextStyle(fontSize: 12, color: Color(0xFF166534)))),
                  if (widget.bonusHours > 0)
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text('Bonus: Gratis +${widget.bonusHours} jam', style: const TextStyle(fontSize: 12, color: Color(0xFF166534), fontWeight: FontWeight.w600))),
                  const SizedBox(height: 8),
                  Text('Promo tidak dapat digabung dengan voucher.', style: TextStyle(fontSize: 12, color: AppColors.textPrimary)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _promoId = null),
                      child: const Text('Hapus promo'),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
            ],

            _sectionTitle('Voucher Diskon', Icons.confirmation_number_outlined),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: _loadingVouchers
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
                    )
                  : _hasPromo
                      ? Text('Voucher tidak bisa dipakai bersama promo. Hapus promo jika ingin memakai voucher.', style: TextStyle(color: AppColors.textSecondary, fontSize: 13))
                      : _discountVouchers.isEmpty
                          ? Text('Belum ada voucher diskon yang bisa dipakai.', style: TextStyle(color: AppColors.textSecondary, fontSize: 13))
                          : DropdownButtonFormField<int?>(
                              initialValue: _selectedVoucherId,
                              isExpanded: true,
                              decoration: const InputDecoration(border: InputBorder.none, contentPadding: EdgeInsets.zero),
                              hint: const Text('Pilih voucher diskon'),
                              items: [
                                const DropdownMenuItem<int?>(value: null, child: Text('Tanpa voucher')),
                                ..._discountVouchers.map((v) {
                                  final id = (v['id'] as num?)?.toInt();
                                  final title = (v['reward_title'] ?? v['reward']?['title'] ?? 'Voucher').toString();
                                  final percent = (v['discount_percent'] as num?)?.toInt() ?? 0;
                                  final venue = (v['venue'] ?? 'Semua venue').toString();
                                  return DropdownMenuItem<int?>(
                                    value: id,
                                    child: Text('$title ($percent%) - $venue', overflow: TextOverflow.ellipsis),
                                  );
                                }),
                              ],
                              onChanged: (value) => setState(() {
                                _selectedVoucherId = value;
                                if (value != null) _promoId = null;
                              }),
                            ),
            ),
            if (_discountAmount > 0) ...[
              const SizedBox(height: 8),
              Text('Diskon: -${_formatRupiah(_discountAmount)}', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
            ],

            const SizedBox(height: 24),

            // --- Metode Pembayaran ---
            _sectionTitle(
              "Metode Pembayaran",
              Icons.account_balance_wallet_outlined,
            ),
            const SizedBox(height: 12),
            _paymentOption(
              value: 'Midtrans',
              title: 'Midtrans',
              subtitle: 'Pembayaran online (QRIS, transfer, e-wallet)',
              icon: Icons.credit_card_rounded,
              accent: const Color(0xFF2563EB),
            ),
            const SizedBox(height: 10),
            _paymentOption(
              value: 'Cash',
              title: 'Bayar di Tempat',
              subtitle: 'Bayar langsung saat datang ke venue',
              icon: Icons.storefront_outlined,
              accent: AppColors.primary,
            ),

            const SizedBox(height: 16),

            // --- Catatan keamanan ---
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.lightGreen,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Transaksi aman dan terenkripsi. Booking berstatus Menunggu "
                      "sampai pembayaran dikonfirmasi admin venue.",
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textPrimary,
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
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, -4),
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
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: _isLoading ? null : _handlePayment,
                  icon: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: AppColors.surface,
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
                    style: const TextStyle(
                      color: AppColors.surface,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.border,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 42,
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

  Widget _sectionTitle(String text, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: AppColors.textPrimary,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _divider() => const Divider(height: 1, color: Color(0xFFEEF2EF));

  Widget _summaryRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.lightGreen,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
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
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.05) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : AppColors.border,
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
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? accent : AppColors.textSecondary,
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

