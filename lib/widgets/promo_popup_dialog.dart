import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/popup_banner_model.dart';
import '../theme/app_theme.dart';
import 'app_network_image.dart';

class PromoPopupDialog extends StatefulWidget {
  const PromoPopupDialog({super.key, required this.banners});

  final List<PopupBanner> banners;

  /// Tampilkan pop-up untuk banner yang belum dilihat hari ini.
  /// Mengembalikan banner yang dipilih user untuk "Lihat Detail", atau null.
  static Future<PopupBanner?> show(
    BuildContext context,
    List<PopupBanner> banners,
  ) async {
    if (banners.isEmpty) return null;

    final today = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final unseen = banners
        .where((b) => !(prefs.getBool(b.seenKey(today)) ?? false))
        .toList();

    if (unseen.isEmpty) return null;
    if (!context.mounted) return null;

    // Tandai sudah dilihat hari ini saat pop-up ditampilkan.
    for (final banner in unseen) {
      await prefs.setBool(banner.seenKey(today), true);
    }
    if (!context.mounted) return null;

    final selected = await showDialog<PopupBanner>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (dialogContext) {
        return PromoPopupDialog(banners: unseen);
      },
    );

    return selected;
  }

  @override
  State<PromoPopupDialog> createState() => _PromoPopupDialogState();
}

class _PromoPopupDialogState extends State<PromoPopupDialog> {
  late final PageController _pageController;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banners = widget.banners;
    final media = MediaQuery.of(context);
    final maxWidth = media.size.width > 420 ? 380.0 : media.size.width - 40;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 430,
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: banners.length,
                        onPageChanged: (i) => setState(() => _index = i),
                        itemBuilder: (context, i) {
                          return _BannerCard(
                            banner: banners[i],
                            onViewDetail: () =>
                                Navigator.of(context).pop(banners[i]),
                          );
                        },
                      ),
                    ),
                    if (banners.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(banners.length, (i) {
                            final active = i == _index;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              width: active ? 18 : 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: active
                                    ? AppColors.primary
                                    : const Color(0xFFD3DDD8),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            );
                          }),
                        ),
                      ),
                  ],
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.35),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).pop(),
                      child: const SizedBox(
                        width: 34,
                        height: 34,
                        child: Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.banner, required this.onViewDetail});

  final PopupBanner banner;
  final VoidCallback onViewDetail;

  @override
  Widget build(BuildContext context) {
    final isPromo = banner.isPromo;
    final description = (banner.description ?? '').trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 210,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AppNetworkImage(
                banner.imageUrl,
                width: double.infinity,
                height: 210,
                fit: BoxFit.cover,
                fallbackIcon: isPromo
                    ? Icons.local_offer_rounded
                    : Icons.emoji_events_rounded,
                fallbackIconColor: AppColors.primary,
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.08),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color:
                        isPromo ? AppColors.lightGreen : const Color(0xFFFFF4DB),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: isPromo
                          ? const Color(0xFFB9E3CA)
                          : const Color(0xFFF2D48A),
                    ),
                  ),
                  child: Text(
                    banner.badgeLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color:
                          isPromo ? AppColors.primary : const Color(0xFF9A6700),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  banner.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description.isNotEmpty
                      ? description
                      : (isPromo
                          ? 'Lihat detail promo dan manfaatkan penawarannya sebelum berakhir.'
                          : 'Lihat detail event dan jangan lewatkan keseruannya.'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: onViewDetail,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Lihat Detail'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
