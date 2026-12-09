import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

class SkeletonPalette {
  static const base = Color(0xFFE5E7EB);
  static const highlight = Color(0xFFF5F6F8);
}

class AppSkeleton extends StatelessWidget {
  const AppSkeleton({super.key, required this.child, this.period = const Duration(milliseconds: 1400)});
  final Widget child;
  final Duration period;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: SkeletonPalette.base,
      highlightColor: SkeletonPalette.highlight,
      period: period,
      child: child,
    );
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, required this.width, required this.height, this.borderRadius = 10});
  final double width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(borderRadius)),
    );
  }
}

class SkeletonCircle extends StatelessWidget {
  const SkeletonCircle({super.key, required this.size});
  final double size;
  @override
  Widget build(BuildContext context) {
    return Container(width: size, height: size, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle));
  }
}

/// HOME: skeleton hanya untuk area dinamis (carousel + section + grid venue).
/// Header lokasi/sapaan/search dan panel kategori+poin tetap dirender asli.
class HomeVenuesSkeleton extends StatelessWidget {
  const HomeVenuesSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppSkeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HomeCarouselSkeleton(),
          SizedBox(height: 20),
          _HomeSectionHeaderSkeleton(),
          SizedBox(height: 12),
          _HomeVenueGridSkeleton(),
        ],
      ),
    );
  }
}

class _HomeCarouselSkeleton extends StatelessWidget {
  const _HomeCarouselSkeleton();
  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 20),
      child: SkeletonBox(width: double.infinity, height: 190, borderRadius: 16),
    );
  }
}

class _HomeSectionHeaderSkeleton extends StatelessWidget {
  const _HomeSectionHeaderSkeleton();
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: const [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 160, height: 18, borderRadius: 6),
                SizedBox(height: 8),
                SkeletonBox(width: 200, height: 12, borderRadius: 6),
              ],
            ),
          ),
          SizedBox(width: 12),
          SkeletonBox(width: 92, height: 30, borderRadius: 10),
        ],
      ),
    );
  }
}

class _HomeVenueGridSkeleton extends StatelessWidget {
  const _HomeVenueGridSkeleton();
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 4,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 0.72,
        ),
        itemBuilder: (context, index) => const _VenueCardSkeleton(),
      ),
    );
  }
}

class _VenueCardSkeleton extends StatelessWidget {
  const _VenueCardSkeleton();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AspectRatio(
            aspectRatio: 1.15,
            child: SkeletonBox(width: double.infinity, height: double.infinity, borderRadius: 0),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                    child: const SkeletonBox(width: 44, height: 10, borderRadius: 4),
                  ),
                  const SizedBox(height: 8),
                  const SkeletonBox(width: double.infinity, height: 12, borderRadius: 5),
                  const SizedBox(height: 6),
                  const SkeletonBox(width: 90, height: 12, borderRadius: 5),
                  const SizedBox(height: 8),
                  const SkeletonBox(width: 110, height: 10, borderRadius: 5),
                  const Spacer(),
                  Row(
                    children: const [
                      Expanded(child: SkeletonBox(width: double.infinity, height: 12, borderRadius: 5)),
                      SizedBox(width: 8),
                      SkeletonBox(width: 28, height: 28, borderRadius: 8),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// BOOKING SAYA: skeleton card booking (badge status, judul venue, tanggal/jam, aksi).
class BookingListSkeleton extends StatelessWidget {
  const BookingListSkeleton({super.key, this.itemCount = 3});
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, _) => const _BookingCardSkeleton(),
      ),
    );
  }
}

class _BookingCardSkeleton extends StatelessWidget {
  const _BookingCardSkeleton();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBox(width: double.infinity, height: 150, borderRadius: 0),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBox(width: 180, height: 16, borderRadius: 6),
                          SizedBox(height: 8),
                          SkeletonBox(width: 120, height: 12, borderRadius: 6),
                        ],
                      ),
                    ),
                    SizedBox(width: 12),
                    SkeletonBox(width: 72, height: 28, borderRadius: 999),
                  ],
                ),
                const SizedBox(height: 14),
                _infoRow(),
                const SizedBox(height: 10),
                _infoRow(),
                const SizedBox(height: 10),
                _infoRow(width: 170),
                const SizedBox(height: 16),
                Row(
                  children: const [
                    Expanded(child: SkeletonBox(width: double.infinity, height: 42, borderRadius: 10)),
                    SizedBox(width: 10),
                    Expanded(child: SkeletonBox(width: double.infinity, height: 42, borderRadius: 10)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _infoRow({double width = 210}) {
    return Row(
      children: [
        const SkeletonBox(width: 16, height: 16, borderRadius: 4),
        const SizedBox(width: 10),
        SkeletonBox(width: width, height: 12, borderRadius: 5),
      ],
    );
  }
}

/// EVENT/MATCH: skeleton card event (banner, judul, tanggal, lokasi, kuota/harga, tombol).
class EventListSkeleton extends StatelessWidget {
  const EventListSkeleton({super.key, this.itemCount = 3});
  final int itemCount;
  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(15),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (_, _) => const _EventCardSkeleton(),
      ),
    );
  }
}

class _EventCardSkeleton extends StatelessWidget {
  const _EventCardSkeleton();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBox(width: double.infinity, height: 150, borderRadius: 0),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: const [
                    SkeletonBox(width: 86, height: 24, borderRadius: 999),
                    Spacer(),
                    SkeletonBox(width: 92, height: 28, borderRadius: 999),
                  ],
                ),
                const SizedBox(height: 12),
                const SkeletonBox(width: 220, height: 16, borderRadius: 6),
                const SizedBox(height: 10),
                const SkeletonBox(width: 140, height: 12, borderRadius: 6),
                const SizedBox(height: 12),
                const SkeletonBox(width: double.infinity, height: 12, borderRadius: 5),
                const SizedBox(height: 8),
                const SkeletonBox(width: double.infinity, height: 12, borderRadius: 5),
                const SizedBox(height: 8),
                const SkeletonBox(width: 180, height: 12, borderRadius: 5),
                const SizedBox(height: 8),
                const SkeletonBox(width: 150, height: 12, borderRadius: 5),
                const SizedBox(height: 16),
                const SkeletonBox(width: double.infinity, height: 44, borderRadius: 10),
                const SizedBox(height: 10),
                const SkeletonBox(width: double.infinity, height: 42, borderRadius: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// PROFIL: avatar lingkar, nama, email, dan daftar menu.
class ProfileSkeleton extends StatelessWidget {
  const ProfileSkeleton({super.key});
  @override
  Widget build(BuildContext context) {
    return const AppSkeleton(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, 28, 20, 24),
        child: Column(
          children: [
            SkeletonCircle(size: 96),
            SizedBox(height: 16),
            SkeletonBox(width: 160, height: 20, borderRadius: 6),
            SizedBox(height: 10),
            SkeletonBox(width: 210, height: 12, borderRadius: 6),
            SizedBox(height: 8),
            SkeletonBox(width: 120, height: 12, borderRadius: 6),
            SizedBox(height: 28),
            _MenuTileSkeleton(),
            SizedBox(height: 12),
            _MenuTileSkeleton(),
            SizedBox(height: 12),
            _MenuTileSkeleton(),
            SizedBox(height: 12),
            _MenuTileSkeleton(),
            SizedBox(height: 12),
            _MenuTileSkeleton(),
          ],
        ),
      ),
    );
  }
}

class _MenuTileSkeleton extends StatelessWidget {
  const _MenuTileSkeleton();
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: const Row(
        children: [
          SkeletonCircle(size: 38),
          SizedBox(width: 14),
          Expanded(child: SkeletonBox(width: double.infinity, height: 14, borderRadius: 6)),
          SizedBox(width: 12),
          SkeletonBox(width: 18, height: 18, borderRadius: 5),
        ],
      ),
    );
  }
}

/// POIN: ringkasan saldo/kartu poin + list reward/voucher.
class PointCenterSkeleton extends StatelessWidget {
  const PointCenterSkeleton({super.key});
  @override
  Widget build(BuildContext context) {
    return const AppSkeleton(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 0, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: SkeletonBox(width: double.infinity, height: 140, borderRadius: 20),
            ),
            SizedBox(height: 16),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Expanded(child: SkeletonBox(width: double.infinity, height: 40, borderRadius: 12)),
                  SizedBox(width: 10),
                  Expanded(child: SkeletonBox(width: double.infinity, height: 40, borderRadius: 12)),
                ],
              ),
            ),
            SizedBox(height: 16),
            _RewardCardSkeleton(),
            SizedBox(height: 12),
            _RewardCardSkeleton(),
            SizedBox(height: 12),
            _RewardCardSkeleton(),
          ],
        ),
      ),
    );
  }
}

class _RewardCardSkeleton extends StatelessWidget {
  const _RewardCardSkeleton();
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: const Row(
        children: [
          SkeletonBox(width: 72, height: 72, borderRadius: 14),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: double.infinity, height: 14, borderRadius: 6),
                SizedBox(height: 8),
                SkeletonBox(width: 140, height: 11, borderRadius: 6),
                SizedBox(height: 10),
                SkeletonBox(width: 90, height: 28, borderRadius: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Generic list skeleton (dipakai screen lain yang belum punya layout khusus).
class SkeletonListPage extends StatelessWidget {
  const SkeletonListPage({
    super.key,
    this.itemCount = 5,
    this.itemHeight = 110,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 16, 24),
    this.hasHeader = true,
  });
  final int itemCount;
  final double itemHeight;
  final EdgeInsets padding;
  final bool hasHeader;

  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        itemCount: itemCount + (hasHeader ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          if (hasHeader && index == 0) {
            return const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 180, height: 20, borderRadius: 6),
                  SizedBox(height: 8),
                  SkeletonBox(width: 240, height: 12, borderRadius: 6),
                ],
              ),
            );
          }
          return _GenericCardSkeleton(height: itemHeight);
        },
      ),
    );
  }
}

class _GenericCardSkeleton extends StatelessWidget {
  const _GenericCardSkeleton({required this.height});
  final double height;
  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          SkeletonBox(width: height - 24, height: height - 24, borderRadius: 12),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SkeletonBox(width: double.infinity, height: 14, borderRadius: 6),
                SizedBox(height: 10),
                SkeletonBox(width: 160, height: 11, borderRadius: 6),
                SizedBox(height: 10),
                SkeletonBox(width: 100, height: 11, borderRadius: 6),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Detail/generic page skeleton (image header + content blocks).
class DetailPageSkeleton extends StatelessWidget {
  const DetailPageSkeleton({super.key});
  @override
  Widget build(BuildContext context) {
    return const AppSkeleton(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(width: double.infinity, height: 260, borderRadius: 0),
            Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 220, height: 22, borderRadius: 6),
                  SizedBox(height: 12),
                  SkeletonBox(width: 160, height: 14, borderRadius: 6),
                  SizedBox(height: 20),
                  SkeletonBox(width: double.infinity, height: 12, borderRadius: 6),
                  SizedBox(height: 10),
                  SkeletonBox(width: double.infinity, height: 12, borderRadius: 6),
                  SizedBox(height: 10),
                  SkeletonBox(width: 240, height: 12, borderRadius: 6),
                  SizedBox(height: 24),
                  SkeletonBox(width: 140, height: 18, borderRadius: 6),
                  SizedBox(height: 12),
                  SkeletonBox(width: double.infinity, height: 90, borderRadius: 14),
                  SizedBox(height: 12),
                  SkeletonBox(width: double.infinity, height: 90, borderRadius: 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
