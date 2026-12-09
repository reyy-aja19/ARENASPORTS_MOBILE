import 'package:flutter/material.dart';

import '../models/field_model.dart';
import '../utils/currency_format.dart';
import 'app_network_image.dart';

class VenueCard extends StatelessWidget {
  const VenueCard({
    super.key,
    required this.field,
    required this.onTap,
    this.distanceMeters,
    this.reason,
  });

  final FieldModel field;
  final VoidCallback onTap;
  final double? distanceMeters;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final distance = distanceMeters;
    final location = (field.address ?? field.city ?? '').trim();
    final hasPrice = field.cheapestCourtPrice > 0;
    final rating = field.rating;
    final reviewCount = field.reviewCount;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Gambar ikut menyesuaikan sisa tinggi kartu supaya teks di
            // bawahnya tidak meluap (overflow) pada layar sempit.
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppNetworkImage(
                    field.imageUrl,
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                    fallbackIcon: field.type.toLowerCase().contains('badminton')
                        ? Icons.sports_tennis
                        : Icons.sports_soccer,
                    fallbackIconColor: const Color(0xFF00A32A),
                  ),
                  if (distance != null)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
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
                              distance < 1000
                                  ? '${distance.round()} m'
                                  : '${(distance / 1000).toStringAsFixed(1)} km',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    field.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.25,
                      color: Color(0xFF1E2A2B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: 12,
                        color: Colors.grey.shade500,
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text(
                          location.isNotEmpty
                              ? location
                              : 'Lokasi belum tersedia',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        size: 13,
                        color: Color(0xFFF59E0B),
                      ),
                      const SizedBox(width: 2),
                      Text(
                        rating > 0 ? rating.toStringAsFixed(1) : 'Baru',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E2A2B),
                        ),
                      ),
                      if (reviewCount > 0) ...[
                        const SizedBox(width: 2),
                        Text(
                          '($reviewCount)',
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (reason != null && reason!.trim().isNotEmpty) ...[
                    Text(
                      reason!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF25613C),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    hasPrice
                        ? 'Mulai ${formatRupiah(field.cheapestCourtPrice)}'
                        : 'Lihat harga',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: hasPrice
                          ? const Color(0xFF00A32A)
                          : const Color(0xFF25613C),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  if (hasPrice)
                    Text(
                      '/ jam',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 10,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
