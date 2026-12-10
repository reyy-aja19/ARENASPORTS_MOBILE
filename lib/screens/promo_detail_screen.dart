import 'package:flutter/material.dart';

import '../models/promo_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../widgets/app_network_image.dart';
import '../widgets/skeleton_loading.dart';
import 'detail_screen.dart';

class PromoDetailScreen extends StatefulWidget {
  const PromoDetailScreen({super.key, required this.promoId, this.initialPromo});

  final int promoId;
  final PromoModel? initialPromo;

  @override
  State<PromoDetailScreen> createState() => _PromoDetailScreenState();
}

class _PromoDetailScreenState extends State<PromoDetailScreen> {
  PromoModel? _promo;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _promo = widget.initialPromo;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final promo = await ApiService.instance.promoDetail(widget.promoId);
      if (!mounted) return;
      setState(() {
        _promo = promo;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal memuat promo: $e';
        _loading = false;
      });
    }
  }

  Future<void> _goBooking() async {
    final promo = _promo;
    if (promo == null) return;
    final venueId = promo.venueId ?? (promo.venueIds.length == 1 ? promo.venueIds.first : null);
    if (venueId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih venue dari halaman Home, lalu pilih lapangan untuk memakai promo ini.')),
      );
      return;
    }
    try {
      final detail = await ApiService.instance.venueDetail(venueId);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => DetailScreen(field: detail.venue)),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final promo = _promo;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text('Detail Promo', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        leading: const BackButton(color: Colors.black),
      ),
      body: _loading && promo == null
          ? const DetailPageSkeleton()
          : _error != null && promo == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 8),
                        TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Coba lagi')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 100),
                  children: [
                    if (promo!.bannerUrl != null)
                      AppNetworkImage(promo.bannerUrl, height: 220, width: double.infinity, fit: BoxFit.cover, fallbackIcon: Icons.local_offer_outlined)
                    else
                      Container(
                        height: 180,
                        color: const Color(0xFFEAF7EE),
                        alignment: Alignment.center,
                        child: const Icon(Icons.local_offer_rounded, size: 64, color: Color(0xFF00A32A)),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            _chip(promo.valueLabel ?? promo.typeLabel ?? 'Promo', const Color(0xFF00A32A)),
                            _chip(promo.displayStatus ?? promo.status ?? 'Aktif', Colors.blueGrey),
                            if (promo.remainingQuota != null)
                              _chip('Sisa kuota ${promo.remainingQuota}', Colors.orange),
                          ]),
                          const SizedBox(height: 12),
                          Text(promo.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF1E2A2B))),
                          const SizedBox(height: 6),
                          Text(promo.scopeLabel, style: TextStyle(color: Colors.grey.shade700, fontWeight: FontWeight.w600)),
                          if ((promo.description ?? '').isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Text(promo.description!, style: TextStyle(color: Colors.grey.shade800, height: 1.45)),
                          ],
                          const SizedBox(height: 18),
                          _infoCard('Detail Promo', [
                            _row('Jenis', promo.typeLabel ?? promo.type),
                            _row('Nilai', promo.valueLabel ?? '-'),
                            _row('Periode', promo.periodLabel ?? '-'),
                            _row('Hari', promo.daysLabel ?? 'Setiap hari'),
                            _row('Jam', promo.timeLabel ?? 'Sepanjang jam operasional'),
                            _row('Min. transaksi', promo.minTransaction == null ? '-' : 'Rp ${promo.minTransaction}'),
                            _row('Min. durasi', promo.minHours == null ? '-' : '${promo.minHours} jam'),
                            _row('Kuota', promo.quota == null ? 'Tidak terbatas' : '${promo.usedCount}/${promo.quota} terpakai'),
                          ]),
                          if ((promo.terms ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: 14),
                            _infoCard('Syarat & Ketentuan', [
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(promo.terms!, style: TextStyle(color: Colors.grey.shade800, height: 1.45)),
                              ),
                            ]),
                          ],
                          if (_loading)
                            const Padding(
                              padding: EdgeInsets.only(top: 16),
                              child: Center(child: CircularProgressIndicator(color: Color(0xFF00A32A))),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
      bottomNavigationBar: promo == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _goBooking,
                    icon: const Icon(Icons.calendar_month_rounded),
                    label: const Text('Booking Sekarang', style: TextStyle(fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00A32A),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }

  Widget _infoCard(String title, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE7ECE9))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 10),
        ...children,
      ]),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 110, child: Text(label, style: TextStyle(color: Colors.grey.shade600, fontSize: 12))),
        Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: Color(0xFF1E2A2B)))),
      ]),
    );
  }
}
