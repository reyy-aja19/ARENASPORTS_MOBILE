import 'package:material_ui/material_ui.dart';

import '../models/field_model.dart';
import '../theme/app_theme.dart';
import '../utils/currency_format.dart';
import 'app_network_image.dart';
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

    return Material(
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
                aspectRatio: 1.95,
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
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                (field.promoLabel ?? '').trim().isNotEmpty
                                    ? 'PROMO - ${field.promoLabel}'
                                    : 'PROMO',
                                style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                            ),
                          Spacer(),
                          if (!isOperational)
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warning,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Tutup',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: context.appColors.textPrimary,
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
                  padding: EdgeInsets.fromLTRB(11, 9, 11, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        field.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          height: 1.22,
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
                      SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: () {
                              final promoPrice = field.promoEstimatedPrice;
                              if (!hasPrice) {
                                return Text(
                                  'Harga belum tersedia',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.appColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11.5,
                                  ),
                                );
                              }
                              if (promoPrice != null) {
                                return RichText(
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  text: TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '${formatRupiah(field.cheapestCourtPrice)} ',
                                        style: TextStyle(
                                          color: context.appColors.textSecondary,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 10.5,
                                          decoration: TextDecoration.lineThrough,
                                        ),
                                      ),
                                      TextSpan(
                                        text: 'Mulai ${formatRupiah(promoPrice)}',
                                        style: const TextStyle(
                                          color: Color(0xFFB42318),
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                      TextSpan(
                                        text: '/jam (estimasi promo)',
                                        style: TextStyle(
                                          color: context.appColors.textSecondary,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }
                              return RichText(
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                text: TextSpan(
                                  children: [
                                    TextSpan(
                                      text: 'Mulai dari ',
                                      style: TextStyle(
                                        color: context.appColors.textSecondary,
                                        fontWeight: FontWeight.w500,
                                        fontSize: 10,
                                      ),
                                    ),
                                    TextSpan(
                                      text: formatRupiah(field.cheapestCourtPrice),
                                      style: const TextStyle(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    TextSpan(
                                      text: '/jam',
                                      style: TextStyle(
                                        color: context.appColors.textSecondary,
                                        fontWeight: FontWeight.w500,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }(),
                          ),
                          SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: context.appColors.lightGreen,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: const [
                                Text(
                                  'Detail',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                                SizedBox(width: 2),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 12,
                                  color: AppColors.primary,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
