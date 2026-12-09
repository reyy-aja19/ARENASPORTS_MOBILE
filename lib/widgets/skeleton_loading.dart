import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// Warna dasar skeleton agar konsisten di seluruh app.
class SkeletonPalette {
  static const base = Color(0xFFE5E7EB);
  static const highlight = Color(0xFFF5F6F8);
}

/// Wrapper shimmer reusable untuk semua skeleton screen.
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

/// Blok dasar skeleton dengan bentuk rounded rectangle.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 10,
  });

  final double width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

class SkeletonCircle extends StatelessWidget {
  const SkeletonCircle({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
    );
  }
}

/// Skeleton list kartu generik (riwayat, notifikasi, match, venue, dsb).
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
          return _SkeletonListCard(height: itemHeight);
        },
      ),
    );
  }
}

class _SkeletonListCard extends StatelessWidget {
  const _SkeletonListCard({required this.height});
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
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: const [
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

/// Skeleton untuk halaman profil.
class ProfileSkeleton extends StatelessWidget {
  const ProfileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppSkeleton(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, 24, 20, 24),
        child: Column(
          children: [
            SizedBox(height: 8),
            SkeletonCircle(size: 96),
            SizedBox(height: 16),
            SkeletonBox(width: 160, height: 18, borderRadius: 6),
            SizedBox(height: 10),
            SkeletonBox(width: 220, height: 12, borderRadius: 6),
            SizedBox(height: 28),
            _ProfileTileSkeleton(),
            SizedBox(height: 12),
            _ProfileTileSkeleton(),
            SizedBox(height: 12),
            _ProfileTileSkeleton(),
            SizedBox(height: 12),
            _ProfileTileSkeleton(),
            SizedBox(height: 12),
            _ProfileTileSkeleton(),
          ],
        ),
      ),
    );
  }
}

class _ProfileTileSkeleton extends StatelessWidget {
  const _ProfileTileSkeleton();
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: const [
          SkeletonCircle(size: 36),
          SizedBox(width: 14),
          Expanded(child: SkeletonBox(width: double.infinity, height: 14, borderRadius: 6)),
          SizedBox(width: 12),
          SkeletonBox(width: 20, height: 20, borderRadius: 6),
        ],
      ),
    );
  }
}

/// Skeleton detail/generic page (gambar header + blok konten).
class DetailPageSkeleton extends StatelessWidget {
  const DetailPageSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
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

/// Skeleton untuk halaman utama (Home) yang meniru layout konten asli:
/// carousel banner + header section + grid kartu venue.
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
      child: SkeletonBox(width: double.infinity, height: 190, borderRadius: 20),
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
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 160, height: 18, borderRadius: 6),
                SizedBox(height: 8),
                SkeletonBox(width: 130, height: 12, borderRadius: 6),
              ],
            ),
          ),
          const SkeletonBox(width: 88, height: 32, borderRadius: 16),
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
          const Expanded(
            flex: 6,
            child: SkeletonBox(width: double.infinity, height: double.infinity, borderRadius: 0),
          ),
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  SkeletonBox(width: double.infinity, height: 13, borderRadius: 6),
                  SizedBox(height: 8),
                  SkeletonBox(width: 90, height: 10, borderRadius: 6),
                  Spacer(),
                  SkeletonBox(width: 80, height: 12, borderRadius: 6),
                  SizedBox(height: 8),
                  SkeletonBox(width: double.infinity, height: 28, borderRadius: 8),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
