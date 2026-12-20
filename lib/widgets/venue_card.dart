import 'package:material_ui/material_ui.dart';

import '../models/field_model.dart';
import '../theme/app_theme.dart';
import '../utils/currency_format.dart';
import 'app_network_image.dart';
import 'scroll_fade_up.dart';
import 'points_category_card.dart';

class VenueCard extends StatelessWidget {
  const VenueCard({
    super.key,
    required this.field,
    required this.onTap,
    this.distanceMeters,
    this.reason,
    this.compact = false,
  });

  final FieldModel field;
  final VoidCallback onTap;
  final double? distanceMeters;
  final String? reason;
  final bool compact;

  String _formatDistance(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String _formatReviewCount(int count) {
    if (count >= 1000) {
      final value = count / 1000;
      final text = value >= 10
          ? value.round().toString()
          : value.toStringAsFixed(1).replaceAll('.', ',');
      return '$text rb';
    }
    return count.toString();
  }

  @override
  Widget build(BuildContext context) {
    final distance = distanceMeters;
    final location = (field.city?.trim().isNotEmpty == true
            ? field.city!
            : (field.address ?? ''))
        .trim();
    final hasPrice = field.cheapestCourtPrice > 0;
    final rating = field.rating;
    final reviewCount = field.reviewCount;
    final sport = field.sports.isNotEmpty ? field.sports.first : field.type;
    final isOperational = field.isOperational;
    final isOpenNow = field.isOpenNow;
    final showClosedBadge = !isOperational || !isOpenNow;
    final closedLabel = !isOperational
        ? (field.operationalStatus.trim().isNotEmpty ? field.operationalStatus.trim() : 'Tutup')
        : 'Tutup (Di Luar Jam)';

    return ScrollFadeUp(
      child: Material(
      color: context.appColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: context.appColors.border),
            boxShadow: AppShadows.subtle,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1.6,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AppNetworkImage(
                      field.imageUrl,
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.cover,
                      fallbackIcon: PointsCategoryCard.iconForSport(sport),
                      fallbackIconColor: AppColors.primary,
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.16),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.14),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      right: 8,
                      child: Row(
                        children: [
                          if (field.hasActivePromo)
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  (field.promoLabel ?? '').trim().isNotEmpty
                                      ? 'PROMO - ${field.promoLabel}'
                                      : 'PROMO',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white),
                                ),
                              ),
                            ),
                          const Spacer(),
                          if (showClosedBadge)
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: field.operationalStatus.toLowerCase().contains('perbaikan')
                                      ? Colors.orange.shade700
                                      : (isOpenNow ? const Color(0xFFDC2626) : Colors.orange.shade700),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      field.operationalStatus.toLowerCase().contains('perbaikan')
                                          ? Icons.build_circle_outlined
                                          : Icons.pause_circle_outline,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 3),
                                    Flexible(
                                      child: Text(
                                        closedLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (distance != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.near_me_rounded,
                                    size: 10,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    _formatDistance(distance),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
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
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(11, 8, 11, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                    Text(
                      field.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        height: 1.2,
                        color: context.appColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.star_rounded,
                          size: 14,
                          color: AppColors.warning,
                        ),
                        SizedBox(width: 3),
                        Text(
                          rating > 0 ? rating.toStringAsFixed(1) : 'Baru',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: context.appColors.textPrimary,
                          ),
                        ),
                        if (reviewCount > 0) ...[
                          SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              '(${_formatReviewCount(reviewCount)} ulasan)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                color: context.appColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                        SizedBox(width: 8),
                        Icon(
                          Icons.location_on_outlined,
                          size: 12,
                          color: context.appColors.textSecondary,
                        ),
                        SizedBox(width: 2),
                        Expanded(
                          child: Text(
                            location.isNotEmpty
                                ? location
                                : 'Lokasi belum tersedia',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.appColors.textSecondary,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (reason != null && reason!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        reason!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const Spacer(),
                    () {
                      final promoPrice = field.promoEstimatedPrice;
                      if (!hasPrice) {
                        return Text(
                          'Harga belum tersedia',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.appColors.textSecondary,
                            fontWeight: FontWeight.w500,
                            fontSize: 11.5,
                          ),
                        );
                      }
                      if (promoPrice != null) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              formatRupiah(field.cheapestCourtPrice),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.appColors.textSecondary,
                                fontWeight: FontWeight.w500,
                                fontSize: 10.5,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${formatRupiah(promoPrice)}/jam',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFB42318),
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Mulai dari',
                            maxLines: 1,
                            style: TextStyle(
                              color: context.appColors.textSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatRupiah(field.cheapestCourtPrice)}/jam',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      );
                    }(),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      height: 34,
                      decoration: BoxDecoration(
                        color: !showClosedBadge
                            ? context.appColors.lightGreen
                            : (isOpenNow
                                ? (context.isDark ? const Color(0xFF3A1D1D) : const Color(0xFFFEE2E2))
                                : (context.isDark ? const Color(0xFF3A2A12) : const Color(0xFFFFF7ED))),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            !showClosedBadge ? 'Detail' : closedLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: !showClosedBadge
                                  ? AppColors.primary
                                  : (isOpenNow ? const Color(0xFFB91C1C) : const Color(0xFFB45309)),
                            ),
                          ),
                          if (isOperational) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 13,
                              color: AppColors.primary,
                            ),
                          ],
                        ],
                      ),
                    ),
                    ],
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



