import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import '../widgets/arena_refresh_indicator.dart';

import '../models/promo_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../widgets/app_network_image.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/scroll_fade_up.dart';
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
      backgroundColor: context.appColors.background,
      appBar: ArenaAppBar(title: widget.title),
      body: ArenaRefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? SkeletonListPage()
            : _error != null
                ? ListView(children: [Padding(padding: EdgeInsets.all(24), child: Column(children: [Text(_error!, textAlign: TextAlign.center), TextButton(onPressed: _load, child: Text('Coba lagi'))]))])
                : _promos.isEmpty
                    ? ListView(children: const [SizedBox(height: 120), Center(child: Text('Belum ada promo aktif.'))])
                    : ListView.separated(
                        padding: EdgeInsets.all(16),
                        itemCount: _promos.length,
                        separatorBuilder: (_, _) => SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final promo = _promos[index];
                          return ScrollFadeUp(
                            child: InkWell(
                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PromoDetailScreen(promoId: promo.id, initialPromo: promo))),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              decoration: BoxDecoration(color: context.appColors.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.appColors.border)),
                              clipBehavior: Clip.antiAlias,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (promo.bannerUrl != null)
                                  AppNetworkImage(promo.bannerUrl, height: 140, width: double.infinity, fit: BoxFit.cover, fallbackIcon: Icons.local_offer_outlined)
                                else
                                  Container(height: 100, color: context.appColors.lightGreen, alignment: Alignment.center, child: Icon(Icons.local_offer_rounded, color: AppColors.primary, size: 34)),
                                Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Row(children: [
                                      Container(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: context.appColors.lightGreen, borderRadius: BorderRadius.circular(999)), child: Text(promo.valueLabel ?? promo.typeLabel ?? 'Promo', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w700))),
                                      Spacer(),
                                      if (promo.remainingQuota != null) Text('Sisa ${promo.remainingQuota}', style: TextStyle(fontSize: 11, color: context.appColors.textSecondary)),
                                    ]),
                                    SizedBox(height: 8),
                                    Text(promo.name, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: context.appColors.textPrimary)),
                                    const SizedBox(height: 4),
                                    Text(promo.scopeLabel, style: TextStyle(fontSize: 12, color: context.appColors.textSecondary)),
                                    const SizedBox(height: 2),
                                    Text(promo.periodLabel ?? '-', style: TextStyle(fontSize: 12, color: context.appColors.textSecondary)),
                                  ]),
                                ),
                              ]),
                            ),
                          ),
                          );
                        },
                      ),
      ),
    );
  }
}



