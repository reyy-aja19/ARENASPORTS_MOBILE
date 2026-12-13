import 'package:material_ui/material_ui.dart';

import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../utils/auth_guard.dart';
import 'app_dialog.dart';
import 'app_network_image.dart';
import 'arena_refresh_indicator.dart';
import 'skeleton_loading.dart';
import '../screens/history_screen.dart';
import '../theme/app_theme.dart';

/// Konten poin dan reward berbasis API Laravel.
class PointCenter extends StatefulWidget {
  const PointCenter({super.key, this.refreshSignal});

  /// Sinyal dari navigasi agar halaman memuat ulang saat tab Poin dibuka.
  final Listenable? refreshSignal;

  @override
  State<PointCenter> createState() => _PointCenterState();
}

class _PointCenterState extends State<PointCenter> {
  int _userPoints = 0;
  int _totalSpentPoints = 0;
  int _totalEarnedPoints = 0;
  bool _isGuest = true;
  List<Map<String, dynamic>> _rewards = const [];
  List<Map<String, dynamic>> _redemptions = const [];
  List<Map<String, dynamic>> _pointBalances = const [];
  String? _rewardsError;
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _hasLoadedOnce = false;
  bool _isProcessingRedeem = false;
  int? _processingRewardId;
  bool _isInitializing = false;
  bool _reloadRequested = false;
  int _tabIndex = 0;
  String _rewardFilter = 'all'; // all | item | voucher
  String _voucherFilter = 'active'; // active | used | expired

  @override
  void initState() {
    super.initState();
    SessionService.authRevision.addListener(_onAuthChanged);
    widget.refreshSignal?.addListener(_onExternalRefresh);
    _initializeScreen();
  }

  @override
  void dispose() {
    SessionService.authRevision.removeListener(_onAuthChanged);
    widget.refreshSignal?.removeListener(_onExternalRefresh);
    super.dispose();
  }

  void _onAuthChanged() {
    if (mounted) _initializeScreen();
  }

  void _onExternalRefresh() {
    if (mounted) _initializeScreen();
  }

  Future<void> _initializeScreen() async {
    if (_isInitializing) {
      _reloadRequested = true;
      return;
    }
    _isInitializing = true;
    try {
      await _loadRewards();
    } finally {
      _isInitializing = false;
      if (_reloadRequested && mounted) {
        _reloadRequested = false;
        await _initializeScreen();
      }
    }
  }

  Future<void> _loadRewards() async {
    final isLoggedIn = await SessionService.isLoggedIn();
    if (!mounted) return;

    if (!isLoggedIn) {
      setState(() {
        _isGuest = true;
        _userPoints = 0;
        _rewardsError = 'Login untuk melihat dan menukar reward.';
        _isLoading = false;
        _isRefreshing = false;
        _hasLoadedOnce = true;
      });
      return;
    }

    setState(() {
      _isGuest = false;
      _rewardsError = null;
      if (_hasLoadedOnce) {
        _isRefreshing = true;
      } else {
        _isLoading = true;
      }
    });

    final cachedPoints = await SessionService.points();
    if (mounted) setState(() => _userPoints = cachedPoints);

    try {
      final data = await ApiService.instance.rewards();
      if (!mounted) return;
      final earned = data.pointBalances.fold<int>(0, (sum, b) => sum + ((b['earned_total'] as num?)?.toInt() ?? 0));
      setState(() {
        _userPoints = data.points;
        _totalSpentPoints = data.totalSpentPoints;
          _totalEarnedPoints = earned;
        _pointBalances = data.pointBalances;
        _rewards = data.rewards;
        _redemptions = data.redemptions;
        _rewardsError = null;
        _isLoading = false;
        _isRefreshing = false;
        _hasLoadedOnce = true;
      });
      await SessionService.updateUser({'points': data.points});
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _rewardsError = e is ApiException
            ? e.message
            : 'Gagal memuat reward: $e';
        _isLoading = false;
        _isRefreshing = false;
        _hasLoadedOnce = true;
      });
    }
  }

  Future<void> _handleRedeem(Map<String, dynamic> reward) async {
    final isAuthenticated = await requireAuthenticatedUser(
      context,
      message: 'Login terlebih dahulu untuk menukar reward.',
    );
    if (!mounted || !isAuthenticated) return;

    final rewardId = (reward['id'] as num?)?.toInt() ?? (reward['reward_id'] as num?)?.toInt() ?? 0;
    final rewardName = reward['title']?.toString() ?? reward['name']?.toString() ?? 'Reward';
    final cost = (reward['points_required'] as num?)?.toInt() ?? (reward['points'] as num?)?.toInt() ?? 0;
    final venueName = _rewardVenue(reward);
    final available = _availablePointsForReward(reward);
    final remaining = available - cost;
    final typeLabel = (reward['type_label'] ?? reward['benefit_label'] ?? 'Reward').toString();
    final stock = (reward['stock'] as num?)?.toInt();
    final venueInfo = venueName ?? 'ArenaSports (Global)';
    final imageUrl = _rewardImageUrl(reward);

    if (rewardId == 0) {
      _showSnackBar('Data reward tidak valid. Silakan refresh.', Colors.red);
      return;
    }
    if (stock != null && stock <= 0) {
      _showSnackBar('Stok reward ini sudah habis.', Colors.red);
      return;
    }
    if (available < cost) {
      _showSnackBar('Poin untuk $venueInfo tidak mencukupi.', Colors.red);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        title: const Text('Konfirmasi Penukaran', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AppNetworkImage(imageUrl, width: double.infinity, height: 140, fit: BoxFit.cover,
                errorWidget: Container(height: 140, color: const Color(0xFFF1F5F9), child: const Icon(Icons.card_giftcard, color: AppColors.primary, size: 40))),
            ),
            const SizedBox(height: 12),
            Text(rewardName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.textPrimary)),
            const SizedBox(height: 4),
            Text(typeLabel, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            const SizedBox(height: 12),
            _confirmRow('Poin diperlukan', '$cost poin'),
            _confirmRow('Saldo poin sekarang', '$available poin'),
            _confirmRow('Sisa poin', '${remaining < 0 ? 0 : remaining} poin', valueColor: AppColors.primary),
            const SizedBox(height: 6),
            Text('Berlaku di: $venueInfo', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Konfirmasi Penukaran'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isProcessingRedeem = true;
      _processingRewardId = rewardId;
    });
    try {
      final result = await ApiService.instance.redeemReward(rewardId);
      final redemption = result['redemption'];
      final code = redemption is Map ? redemption['qr_code']?.toString() : null;

      if (!mounted) return;
      await _initializeScreen();
      if (!mounted) return;
      _showSuccessDialog(rewardName, code, venueName);
    } catch (e) {
      if (mounted) {
        _showSnackBar(
          e is ApiException ? e.message : 'Gagal menukarkan poin: $e',
          Colors.red,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessingRedeem = false;
          _processingRewardId = null;
        });
      }
    }
  }

  Widget _confirmRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
          Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: valueColor ?? AppColors.textPrimary)),
        ],
      ),
    );
  }

  void _showSuccessDialog(String rewardName, String? code, String? venueName) {
    showAppInfoDialog(
      context,
      title: 'Penukaran Berhasil',
      message: 'Kamu berhasil menukarkan poin dengan:\n$rewardName',
      icon: Icons.check_circle_rounded,
      buttonLabel: 'Selesai',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _venueBadge(venueName, expanded: true),
          const SizedBox(height: 14),
          const Text(
            'KODE REDEEM KAMU',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.lightGreen,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFBFE5CB)),
            ),
            child: Text(
              code ?? '-',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
                color: AppColors.primary,
              ),
            ),
          ),
          if (code != null && code.isNotEmpty) ...[
            const SizedBox(height: 15),
            Image.network(
              'https://api.qrserver.com/v1/create-qr-code/?size=180x180&data=$code',
              height: 140,
              width: 140,
              errorBuilder: (c, e, s) => const Icon(Icons.qr_code, size: 100),
            ),
            const SizedBox(height: 6),
            Text(
              venueName == null
                  ? 'Tunjukkan kode atau QR ini ke Admin Venue ArenaSports.'
                  : 'Tunjukkan kode atau QR ini ke Admin $venueName.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
          ],
        ],
      ),
    );
  }

  void _showSnackBar(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredRewards = _rewards.where((r) {
      if (_rewardFilter == 'all') return true;
      final type = (r['type'] ?? '').toString();
      if (_rewardFilter == 'item') return type == 'physical';
      return type == 'discount_voucher' || type == 'playtime_voucher';
    }).toList();

    final activeVouchers = _redemptions.where((r) {
      final type = (r['reward_type'] ?? r['reward']?['type'] ?? '').toString();
      final isVoucher = type == 'discount_voucher' || type == 'playtime_voucher';
      final used = r['is_used'] == true || r['used_at'] != null;
      final expired = r['is_expired'] == true || (r['status'] ?? '').toString().toLowerCase() == 'kedaluwarsa';
      return isVoucher && !used && !expired;
    }).toList();
    final usedVouchers = _redemptions.where((r) {
      final type = (r['reward_type'] ?? r['reward']?['type'] ?? '').toString();
      final isVoucher = type == 'discount_voucher' || type == 'playtime_voucher';
      return isVoucher && (r['is_used'] == true || r['used_at'] != null) && !((r['is_expired'] == true) || (r['status'] ?? '').toString().toLowerCase() == 'kedaluwarsa');
    }).toList();
    final expiredVouchers = _redemptions.where((r) {
      final type = (r['reward_type'] ?? r['reward']?['type'] ?? '').toString();
      final isVoucher = type == 'discount_voucher' || type == 'playtime_voucher';
      return isVoucher && ((r['is_expired'] == true) || (r['status'] ?? '').toString().toLowerCase() == 'kedaluwarsa');
    }).toList();
    final visibleVouchers = _voucherFilter == 'active' ? activeVouchers : (_voucherFilter == 'used' ? usedVouchers : expiredVouchers);

    return ArenaRefreshIndicator(
      onRefresh: _initializeScreen,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildPointsSummary(),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment<int>(value: 0, label: Text('Tukar Poin')),
                      ButtonSegment<int>(value: 1, label: Text('Voucher Saya')),
                      ButtonSegment<int>(value: 2, label: Text('Riwayat')),
                    ],
                    selected: {_tabIndex},
                    onSelectionChanged: (v) => setState(() => _tabIndex = v.first),
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      side: const WidgetStatePropertyAll(BorderSide(color: Color(0xFFDCE7DF))),
                      backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.lightGreen : Colors.white),
                      foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.primary : const Color(0xFF475569)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 42,
                  height: 42,
                  child: IconButton(
                    onPressed: _isRefreshing ? null : _initializeScreen,
                    tooltip: 'Refresh',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFDCE7DF)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: _isRefreshing
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary))
                        : const Icon(Icons.refresh, color: AppColors.primary, size: 20),
                  ),
                ),
              ],
            ),
        const SizedBox(height: 14),
        if (_isGuest)
          _buildLoginPrompt()
        else if (_isLoading)
          const PointCenterSkeleton()
        else if (_rewardsError != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Column(children: [
              Text(_rewardsError!, textAlign: TextAlign.center),
              TextButton.icon(onPressed: _initializeScreen, icon: const Icon(Icons.refresh), label: const Text('Coba Lagi')),
            ]),
          )
        else if (_tabIndex == 0) ...[
          _buildFilterChips(),
          const SizedBox(height: 10),
          Text('Poin berlaku berdasarkan venue/scope asal booking. Poin venue tidak bisa dipakai di venue lain.', style: TextStyle(fontSize: 11.5, height: 1.4, color: Colors.grey.shade600)),
          const SizedBox(height: 12),
          if (filteredRewards.isEmpty)
            _buildEmptyState(Icons.card_giftcard_outlined, 'Belum ada hadiah', 'Belum ada reward pada filter ini.')
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredRewards.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 300,
              ),
              itemBuilder: (context, index) => _buildRewardCard(filteredRewards[index]),
            ),
        ] else if (_tabIndex == 1) ...[
          _buildVoucherFilterChips(),
          const SizedBox(height: 10),
          Text('Voucher Diskon dipakai saat checkout booking. Voucher Jam Bermain dipakai saat perpanjangan booking.', style: TextStyle(fontSize: 11.5, height: 1.4, color: Colors.grey.shade600)),
          const SizedBox(height: 12),
          if (visibleVouchers.isEmpty)
            _buildEmptyState(Icons.confirmation_number_outlined, 'Belum ada voucher', _voucherFilter == 'active' ? 'Voucher aktif akan muncul di sini setelah ditukar.' : 'Belum ada voucher pada kategori ini.')
          else
            ...visibleVouchers.map(_buildRedemptionCard),
        ] else ...[
          Row(
            children: [
              const Expanded(
                child: Text('Riwayat Penukaran', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              ),
              Text('${_redemptions.length} item', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ],
          ),
          const SizedBox(height: 10),
          Text('Semua riwayat penukaran poin kamu, termasuk voucher dan hadiah fisik.', style: TextStyle(fontSize: 11.5, height: 1.4, color: Colors.grey.shade600)),
          const SizedBox(height: 12),
          if (_redemptions.isEmpty)
            _buildEmptyState(Icons.history_rounded, 'Belum ada riwayat', 'Riwayat penukaran poin akan muncul di sini setelah kamu menukar reward.')
          else
            ..._redemptions.map(_buildRedemptionCard),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    Widget chip(String value, String label) {
      final selected = _rewardFilter == value;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _rewardFilter = value),
        selectedColor: AppColors.primary,
        labelStyle: TextStyle(color: selected ? Colors.white : const Color(0xFF475569), fontWeight: FontWeight.w600, fontSize: 12),
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
      );
    }
    return Wrap(spacing: 8, runSpacing: 8, children: [chip('all', 'Semua'), chip('item', 'Barang'), chip('voucher', 'Voucher')]);
  }

  Widget _buildVoucherFilterChips() {
    Widget chip(String value, String label, int count) {
      final selected = _voucherFilter == value;
      return ChoiceChip(
        label: Text('$label ($count)'),
        selected: selected,
        onSelected: (_) => setState(() => _voucherFilter = value),
        selectedColor: AppColors.primary,
        labelStyle: TextStyle(color: selected ? Colors.white : const Color(0xFF475569), fontWeight: FontWeight.w600, fontSize: 12),
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
      );
    }
    final active = _redemptions.where((r){ final t=(r['reward_type']??r['reward']?['type']??'').toString(); final isV=t=='discount_voucher'||t=='playtime_voucher'; final used=r['is_used']==true||r['used_at']!=null; final exp=r['is_expired']==true||(r['status']??'').toString().toLowerCase()=='kedaluwarsa'; return isV && !used && !exp; }).length;
    final used = _redemptions.where((r){ final t=(r['reward_type']??r['reward']?['type']??'').toString(); final isV=t=='discount_voucher'||t=='playtime_voucher'; return isV && (r['is_used']==true||r['used_at']!=null) && !(r['is_expired']==true||(r['status']??'').toString().toLowerCase()=='kedaluwarsa'); }).length;
    final expired = _redemptions.where((r){ final t=(r['reward_type']??r['reward']?['type']??'').toString(); final isV=t=='discount_voucher'||t=='playtime_voucher'; return isV && (r['is_expired']==true||(r['status']??'').toString().toLowerCase()=='kedaluwarsa'); }).length;
    return Wrap(spacing: 8, runSpacing: 8, children: [chip('active','Aktif',active), chip('used','Terpakai',used), chip('expired','Kedaluwarsa',expired)]);
  }

  Widget _buildEmptyState(IconData icon, String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(children: [
        Icon(icon, size: 42, color: const Color(0xFF9CA3AF)),
        const SizedBox(height: 10),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F2937))),
        const SizedBox(height: 4),
        Text(subtitle, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
      ]),
    );
  }

  Widget _buildPointsSummary() {
    final globalBalances = _pointBalances.where(_isGlobalBalance).toList();
    final venueBalances = _pointBalances.where((b) => !_isGlobalBalance(b)).toList();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, Color(0xFF0B6A3A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(color: AppColors.primary.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFDE68A), size: 24),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Arena Rewards', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
              SizedBox(height: 2),
              Text('Kumpulkan poin dari setiap booking', style: TextStyle(color: Colors.white70, fontSize: 11.5)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
            child: const Text('Member', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 20),
        const Text('Total Poin Tersedia', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('$_userPoints', style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w800, height: 1.0)),
          const SizedBox(width: 6),
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text('poin', style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 18),
        Row(children: [
          _summaryMetric('Total Diperoleh', '$_totalEarnedPoints'),
          const SizedBox(width: 10),
          _summaryMetric('Total Ditukarkan', '$_totalSpentPoints'),
        ]),
        if (_pointBalances.isNotEmpty) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (globalBalances.isNotEmpty) ...[
                _balanceSectionTitle('Poin Global'),
                ...globalBalances.map(_buildPointBalanceRow),
              ],
              if (venueBalances.isNotEmpty) ...[
                if (globalBalances.isNotEmpty) const SizedBox(height: 6),
                _balanceSectionTitle('Poin per Venue Asal'),
                ...venueBalances.map(_buildPointBalanceRow),
              ],
              if (_pointExpiryNote().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_pointExpiryNote(), style: const TextStyle(color: Colors.white70, fontSize: 10.5, height: 1.35)),
                ),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _balanceSectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }

  bool _isGlobalBalance(Map<String, dynamic> b) {
    final scopeId = _asIntOrNull(b['venue_scope_id']);
    final venueId = _asIntOrNull(b['venue_id']);
    return scopeId == 0 || venueId == null;
  }

  int _balanceValue(Map<String, dynamic> b) {
    final explicit = _asIntOrNull(
      b['balance'] ?? b['available_points'] ?? b['points'] ?? b['remaining_points'],
    );
    if (explicit != null) return explicit;
    final earned = _asIntOrNull(b['earned_total'] ?? b['earned_points'] ?? b['earned']);
    final spent = _asIntOrNull(b['spent_total'] ?? b['spent_points'] ?? b['spent']);
    return (earned ?? 0) - (spent ?? 0);
  }

  Widget _buildPointBalanceRow(Map<String, dynamic> b) {
    final isGlobal = _isGlobalBalance(b);
    final venue = isGlobal
        ? 'Poin Global'
        : (b['venue_name'] ?? b['venue'] ?? b['scope_name'] ?? b['name'] ?? 'Venue').toString();
    final available = _balanceValue(b);
    final earned = _asIntOrNull(b['earned_total'] ?? b['earned_points'] ?? b['earned']);
    final spent = _asIntOrNull(b['spent_total'] ?? b['spent_points'] ?? b['spent']);
    final expiry = _extractExpiry(b);
    final detail = <String>[
      if (earned != null) 'Diperoleh: $earned poin',
      if (spent != null) 'Digunakan: $spent poin',
      if (expiry != null) 'Berlaku sampai ${_formatDate(expiry)}',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(isGlobal ? Icons.public : Icons.store_mall_directory_outlined, size: 13, color: Colors.white70),
            const SizedBox(width: 5),
            Expanded(child: Text(venue, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
          ]),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(detail.join('\n'), style: const TextStyle(color: Colors.white70, fontSize: 10, height: 1.35)),
          ],
        ])),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Text('SALDO', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w600, letterSpacing: 0.4)),
          const SizedBox(height: 2),
          Text('$available poin', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
        ]),
      ]),
    );
  }

  int? _asIntOrNull(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString().trim() ?? '');
  }

  String _pointExpiryNote() {
    final hasExpiry = _pointBalances.any((b) => _extractExpiry(b) != null);
    if (hasExpiry) return 'Masa berlaku poin mengikuti ketentuan tiap venue/scope.';
    return 'Masa berlaku poin mengikuti ketentuan venue/scope asal booking (jika berlaku).';
  }

  String? _extractExpiry(Map<String, dynamic> m) {
    for (final key in const ['expires_at', 'expired_at', 'expiry_date', 'point_expires_at', 'valid_until', 'valid_to', 'ends_at']) {
      final v = m[key]?.toString().trim();
      if (v != null && v.isNotEmpty && v.toLowerCase() != 'null') return v;
    }
    return null;
  }

  Widget _summaryMetric(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white.withValues(alpha: 0.12))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }

  Widget _buildLoginPrompt() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          const Icon(Icons.lock_outline, size: 40, color: AppColors.primary),
          const SizedBox(height: 10),
          const Text(
            'Login diperlukan',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            'Masuk ke akun ArenaSports untuk melihat saldo poin, daftar reward, dan riwayat penukaran.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600, height: 1.4),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () async {
              final authenticated = await requireAuthenticatedUser(
                context,
                message: 'Login untuk melihat poin dan reward kamu.',
              );
              if (authenticated && mounted) _initializeScreen();
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
            ),
            child: const Text('Login'),
          ),
        ],
      ),
    );
  }

  Widget _buildRewardCard(Map<String, dynamic> reward) {
    final title = reward['title']?.toString() ?? reward['name']?.toString() ?? 'Reward';
    final description = reward['description']?.toString() ?? '';
    final imageUrl = _rewardImageUrl(reward);
    final cost = (reward['points_required'] as num?)?.toInt() ?? (reward['points'] as num?)?.toInt() ?? 0;
    final venueName = _rewardVenue(reward);
    final availablePoints = _availablePointsForReward(reward);
    final stock = (reward['stock'] as num?)?.toInt();
    final outOfStock = stock != null && stock <= 0;
    final rewardId = (reward['id'] as num?)?.toInt() ?? (reward['reward_id'] as num?)?.toInt() ?? 0;
    final isProcessingThis = _isProcessingRedeem && _processingRewardId == rewardId;
    final canRedeem = availablePoints >= cost && !outOfStock && rewardId != 0;
    final type = (reward['type'] ?? '').toString();
    final typeLabel = (reward['type_label'] ?? (type == 'physical' ? 'Barang Fisik' : type == 'discount_voucher' ? 'Voucher Diskon' : 'Voucher Jam Bermain')).toString();

    return InkWell(
      onTap: () => _showRewardDetail(reward),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              child: Stack(
                children: [
                  AppNetworkImage(imageUrl, width: double.infinity, height: 110, fit: BoxFit.cover,
                    errorWidget: Container(height: 110, color: AppColors.lightGreen, child: const Icon(Icons.card_giftcard, color: AppColors.primary, size: 34))),
                  Positioned(top: 8, left: 8, child: _typeBadge(typeLabel, type)),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.textPrimary, height: 1.2)),
                  const SizedBox(height: 4),
                  Text(
                    description.isNotEmpty ? description : (reward['benefit_label'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.3),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    venueName ?? 'ArenaSports (Global)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569), fontWeight: FontWeight.w500),
                  ),
                  const Spacer(),
                  Text('$cost Poin', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 13)),
                  if (stock != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('Stok: $stock', style: TextStyle(fontSize: 10, color: Colors.grey.shade500)),
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 38,
                    child: ElevatedButton(
                      onPressed: canRedeem && !_isProcessingRedeem ? () => _handleRedeem(reward) : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFFE9ECEF),
                        disabledForegroundColor: const Color(0xFF6B7280),
                        elevation: 0,
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: isProcessingThis
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : Text(
                              outOfStock ? 'Stok Habis' : (availablePoints < cost ? 'Poin Kurang' : 'Tukar Poin'),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showRewardDetail(Map<String, dynamic> reward) {
    final title = reward['title']?.toString() ?? reward['name']?.toString() ?? 'Reward';
    final description = reward['description']?.toString().trim();
    final terms = (reward['terms'] ?? reward['term'] ?? reward['syarat'] ?? reward['redeem_terms'] ?? reward['conditions'])?.toString().trim();
    final imageUrl = _rewardImageUrl(reward);
    final cost = (reward['points_required'] as num?)?.toInt() ?? (reward['points'] as num?)?.toInt() ?? 0;
    final venueName = _rewardVenue(reward) ?? 'ArenaSports (Global)';
    final stock = (reward['stock'] as num?)?.toInt();
    final type = (reward['type'] ?? '').toString();
    final typeLabel = (reward['type_label'] ?? (type == 'physical' ? 'Barang Fisik' : type == 'discount_voucher' ? 'Voucher Diskon' : 'Voucher Jam Bermain')).toString();
    final validUntil = _extractExpiry(reward);
    final validity = validUntil != null ? _formatDate(validUntil) : 'Mengikuti ketentuan reward / selama stok tersedia';
    final pointsRule = 'Poin yang dipakai harus berasal dari venue/scope yang sesuai dengan reward ini.';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(99)))),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: AppNetworkImage(imageUrl, width: double.infinity, height: 170, fit: BoxFit.cover,
                  errorWidget: Container(height: 170, color: AppColors.lightGreen, child: const Icon(Icons.card_giftcard, color: AppColors.primary, size: 44))),
              ),
              const SizedBox(height: 14),
              _typeBadge(typeLabel, type),
              const SizedBox(height: 8),
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              const SizedBox(height: 10),
              _detailInfoRow('Jumlah poin', '$cost poin'),
              _detailInfoRow('Masa berlaku', validity),
              _detailInfoRow('Venue asal poin', venueName),
              _detailInfoRow('Stok', stock == null ? 'Tersedia' : (stock <= 0 ? 'Habis' : stock.toString())),
              const SizedBox(height: 10),
              const Text('Syarat penukaran', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 6),
              Text(
                (terms != null && terms.isNotEmpty) ? terms : ((description != null && description.isNotEmpty) ? description : 'Tukarkan poin sesuai jumlah yang dibutuhkan. Tunjukkan kode redeem ke admin venue saat digunakan.'),
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700, height: 1.45),
              ),
              const SizedBox(height: 8),
              Text(pointsRule, style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.4)),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () { Navigator.pop(ctx); _handleRedeem(reward); },
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary, padding: const EdgeInsets.symmetric(vertical: 12)),
                  child: const Text('Tukar Poin Ini', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _detailInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 110, child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
      ]),
    );
  }

  Widget _typeBadge(String label, String type) {
    Color bg;
    Color fg;
    if (type == 'physical') { bg = const Color(0xFFEFF6FF); fg = const Color(0xFF1D4ED8); }
    else if (type == 'discount_voucher') { bg = const Color(0xFFFFF7ED); fg = const Color(0xFFC2410C); }
    else { bg = AppColors.lightGreen; fg = AppColors.primary; }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: fg)),
    );
  }

  String _normalizeRedemptionStatus(Map<String, dynamic> redemption) {
    final raw = (redemption['status'] ?? '').toString().toLowerCase().trim();
    final isUsed = redemption['is_used'] == true || raw.contains('terpakai') || raw.contains('used') || raw == 'sudah digunakan';
    final isExpired = redemption['is_expired'] == true || raw.contains('kedaluwarsa') || raw.contains('expired');
    if (isExpired) return 'Kedaluwarsa';
    if (isUsed) return 'Sudah digunakan';
    if (raw.contains('tolak') || raw.contains('reject') || raw.contains('declin')) return 'Ditolak';
    if (raw.contains('setuju') || raw.contains('approve') || raw.contains('aktif') || raw.contains('active') || raw.contains('ready') || raw.contains('siap')) return 'Disetujui';
    if (raw.contains('menunggu') || raw.contains('pending') || raw.contains('proses')) return 'Menunggu';
    if (raw.isEmpty) return 'Menunggu';
    // fallback: capitalize original
    return redemption['status'].toString();
  }

  Widget _buildRedemptionCard(Map<String, dynamic> redemption) {
    final title = redemption['reward_title']?.toString() ?? 'Reward';
    final code = redemption['qr_code']?.toString() ?? '-';
    final status = _normalizeRedemptionStatus(redemption);
    final redeemedAt = redemption['redeemed_at']?.toString();
    final venueName = _rewardVenue(redemption);
    final type = (redemption['reward_type'] ?? redemption['reward']?['type'] ?? '').toString();
    final typeLabel = (redemption['reward_type_label'] ?? (type == 'discount_voucher' ? 'Voucher Diskon' : type == 'playtime_voucher' ? 'Voucher Jam Bermain' : 'Barang Fisik')).toString();
    final expiresAt = redemption['expires_at']?.toString();
    final rawStatus = (redemption['status'] ?? '').toString().toLowerCase();
    final isUsed = status == 'Sudah digunakan';
    final isExpired = status == 'Kedaluwarsa' || redemption['is_expired'] == true || rawStatus.contains('kedaluwarsa');
    final isActiveVoucher = (type == 'discount_voucher' || type == 'playtime_voucher') && !isUsed && !isExpired && (redemption['can_use'] == true || status == 'Disetujui');

    Color chipColor;
    Color chipBg;
    if (isExpired) { chipColor = const Color(0xFFB91C1C); chipBg = const Color(0xFFFEE2E2); }
    else if (status == 'Ditolak') { chipColor = const Color(0xFFB91C1C); chipBg = const Color(0xFFFEE2E2); }
    else if (isUsed) { chipColor = const Color(0xFFB45309); chipBg = const Color(0xFFFFF7ED); }
    else if (status == 'Menunggu') { chipColor = const Color(0xFF1D4ED8); chipBg = const Color(0xFFEFF6FF); }
    else { chipColor = const Color(0xFF047857); chipBg = const Color(0xFFECFDF5); }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 42, height: 42,
            decoration: BoxDecoration(color: AppColors.lightGreen, borderRadius: BorderRadius.circular(12)),
            child: Icon(type == 'physical' ? Icons.inventory_2_outlined : Icons.confirmation_number_outlined, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
            const SizedBox(height: 2),
            Text(typeLabel, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
          ])),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(999)),
            child: Text(status, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: chipColor)),
          ),
        ]),
        const SizedBox(height: 12),
        _voucherInfoRow('Kode', code),
        _voucherInfoRow('Venue', venueName ?? 'ArenaSports (Global)'),
        _voucherInfoRow('Berlaku sampai', _formatDate(expiresAt)),
        _voucherInfoRow('Ditukar', _formatDate(redeemedAt)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _showRedemptionQr(title, code, venueName),
              icon: const Icon(Icons.qr_code_2, size: 16),
              label: const Text('Lihat Kode/QR'),
              style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF334155), side: const BorderSide(color: Color(0xFFDCE3EA)), padding: const EdgeInsets.symmetric(vertical: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            ),
          ),
          if (isActiveVoucher) ...[
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: () => _showUseVoucherInfo(type, venueName),
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary, padding: const EdgeInsets.symmetric(vertical: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                child: const Text('Gunakan', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ]),
      ]),
    );
  }

  Widget _voucherInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        SizedBox(width: 92, child: Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade600))),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 11.5, color: AppColors.textPrimary, fontWeight: FontWeight.w500))),
      ]),
    );
  }

  void _showUseVoucherInfo(String type, String? venueName) {
    final isDiscount = type == 'discount_voucher';
    final venue = venueName ?? 'venue yang berlaku';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(isDiscount ? 'Gunakan Voucher Diskon' : 'Gunakan Voucher Jam Bermain', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        content: Text(
          isDiscount
              ? 'Pilih lapangan di $venue, lanjutkan sampai halaman Checkout, lalu pilih voucher diskon pada bagian "Voucher Diskon".'
              : 'Buka Riwayat/Booking Saya, pilih booking lunas di $venue, lalu tekan "Perpanjang Durasi" dan pilih voucher jam bermain.',
          style: TextStyle(fontSize: 13, color: Colors.grey.shade700, height: 1.45),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (isDiscount) {
                Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
              } else {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen()));
              }
            },
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            child: Text(isDiscount ? 'Ke Booking' : 'Buka Riwayat'),
          ),
        ],
      ),
    );
  }

  Widget _venueBadge(String? venueName, {bool expanded = false}) {
    final isGlobal = venueName == null || venueName.trim().isEmpty;
    final label = isGlobal ? 'Semua Venue ArenaSports' : venueName;
    final icon = isGlobal ? Icons.public : Icons.store_mall_directory_outlined;
    final bg = isGlobal ? const Color(0xFFF1F5F9) : AppColors.lightGreen;
    final fg = isGlobal ? const Color(0xFF475569) : AppColors.primary;

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg), overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    if (!expanded) return chip;
    return Align(alignment: Alignment.center, child: chip);
  }

  String? _rewardImageUrl(Map<String, dynamic> reward) {
    for (final key in const ['image_url', 'image', 'photo_url', 'photo', 'thumbnail', 'thumbnail_url', 'banner_url']) {
      final value = reward[key]?.toString().trim();
      if (value != null && value.isNotEmpty && value.toLowerCase() != 'null') return value;
    }
    final nestedReward = reward['reward'];
    if (nestedReward is Map) {
      for (final key in const ['image_url', 'image', 'photo_url', 'photo', 'thumbnail', 'thumbnail_url']) {
        final value = nestedReward[key]?.toString().trim();
        if (value != null && value.isNotEmpty && value.toLowerCase() != 'null') return value;
      }
    }
    return null;
  }

  int _availablePointsForReward(Map<String, dynamic> reward) {
    final explicit = _asIntOrNull(reward['available_points']);
    if (explicit != null) return explicit;

    final venueId = _rewardVenueId(reward);
    if (venueId != null) {
      for (final balance in _pointBalances) {
        if (_asIntOrNull(balance['venue_id']) == venueId) {
          return _balanceValue(balance);
        }
      }
    }

    final venueName = _rewardVenue(reward);
    if (venueName != null) {
      final target = venueName.trim().toLowerCase();
      for (final balance in _pointBalances) {
        final name = (balance['venue_name'] ?? balance['venue'] ?? balance['scope_name'] ?? balance['name'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        if (name == target) return _balanceValue(balance);
      }
      // Reward khusus venue tidak boleh memakai saldo global/venue lain.
      return 0;
    }

    // Reward global memakai total saldo seluruh scope (sesuai API).
    return _userPoints;
  }

  int? _rewardVenueId(Map<String, dynamic> reward) {
    final direct = _asIntOrNull(reward['venue_id']);
    if (direct != null) return direct == 0 ? null : direct;
    final nestedReward = reward['reward'];
    if (nestedReward is Map) {
      final nested = _asIntOrNull(nestedReward['venue_id']);
      if (nested != null) return nested == 0 ? null : nested;
    }
    return null;
  }

  String? _rewardVenue(Map<String, dynamic> reward) {
    final directVenue = reward['venue']?.toString().trim();
    if (directVenue != null && directVenue.isNotEmpty && directVenue.toLowerCase() != 'null') {
      return directVenue;
    }
    final venueName = reward['venue_name']?.toString().trim();
    if (venueName != null && venueName.isNotEmpty && venueName.toLowerCase() != 'null') {
      return venueName;
    }
    final nestedReward = reward['reward'];
    if (nestedReward is Map) {
      final nestedVenue = nestedReward['venue']?.toString().trim();
      if (nestedVenue != null && nestedVenue.isNotEmpty && nestedVenue.toLowerCase() != 'null') {
        return nestedVenue;
      }
      final nestedVenueName = nestedReward['venue_name']?.toString().trim();
      if (nestedVenueName != null && nestedVenueName.isNotEmpty && nestedVenueName.toLowerCase() != 'null') {
        return nestedVenueName;
      }
    }
    return null;
  }

  String _formatDate(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
  }

  void _showRedemptionQr(String title, String code, String? venueName) {
    final venueInfo = venueName == null ? 'Berlaku di semua venue ArenaSports.' : 'Berlaku di $venueName.';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Image.network(
                'https://api.qrserver.com/v1/create-qr-code/?size=220x220&data=${Uri.encodeComponent(code)}',
                width: 180,
                height: 180,
                errorBuilder: (context, error, stackTrace) => const SizedBox(width: 180, height: 180, child: Center(child: Icon(Icons.qr_code_2, size: 72, color: Colors.grey))),
              ),
            ),
            const SizedBox(height: 12),
            Text(code, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.8)),
            const SizedBox(height: 8),
            Text(venueInfo, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup'))],
      ),
    );
  }

  
}





