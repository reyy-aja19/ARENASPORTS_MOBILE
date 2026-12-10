import 'package:flutter/material.dart';

import '../models/promo_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../widgets/app_network_image.dart';
import '../widgets/skeleton_loading.dart';
import 'promo_detail_screen.dart';

class PromoListScreen extends StatefulWidget {
  const PromoListScreen({super.key, this.venueId, this.title = 'Promo ArenaSports'});
  final int? venueId;
  final String title;

  @override
  State<PromoListScreen> createState() => _PromoListScreenState();
}

class _PromoListScreenState extends State<PromoListScreen> {
  bool _loading = true;
  String? _error;
  List<PromoModel> _promos = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await ApiService.instance.promos(venueId: widget.venueId, perPage: 50);
      if (!mounted) return;
      setState(() { _promos = data.promos; _loading = false; });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = 'Gagal memuat promo: $e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(title: Text(widget.title, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)), backgroundColor: Colors.white, elevation: 0, leading: const BackButton(color: Colors.black)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const SkeletonListPage()
            : _error != null
                ? ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Column(children: [Text(_error!, textAlign: TextAlign.center), TextButton(onPressed: _load, child: const Text('Coba lagi'))]))])
                : _promos.isEmpty
                    ? ListView(children: const [SizedBox(height: 120), Center(child: Text('Belum ada promo aktif.'))])
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _promos.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final promo = _promos[index];
                          return InkWell(
                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PromoDetailScreen(promoId: promo.id, initialPromo: promo))),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE7ECE9))),
                              clipBehavior: Clip.antiAlias,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (promo.bannerUrl != null)
                                  AppNetworkImage(promo.bannerUrl, height: 140, width: double.infinity, fit: BoxFit.cover, fallbackIcon: Icons.local_offer_outlined)
                                else
                                  Container(height: 100, color: const Color(0xFFEAF7EE), alignment: Alignment.center, child: const Icon(Icons.local_offer_rounded, color: Color(0xFF00A32A), size: 34)),
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Row(children: [
                                      Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFEAF7EE), borderRadius: BorderRadius.circular(999)), child: Text(promo.valueLabel ?? promo.typeLabel ?? 'Promo', style: const TextStyle(color: Color(0xFF008F25), fontSize: 11, fontWeight: FontWeight.w700))),
                                      const Spacer(),
                                      if (promo.remainingQuota != null) Text('Sisa ${promo.remainingQuota}', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                                    ]),
                                    const SizedBox(height: 8),
                                    Text(promo.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF1E2A2B))),
                                    const SizedBox(height: 4),
                                    Text(promo.scopeLabel, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                                    const SizedBox(height: 2),
                                    Text(promo.periodLabel ?? '-', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                                  ]),
                                ),
                              ]),
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}
