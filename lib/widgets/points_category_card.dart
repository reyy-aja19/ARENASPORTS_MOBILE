import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Filter kategori olahraga horizontal untuk Home Screen.
/// Mengikuti daftar olahraga yang tersedia dari backend, dengan fallback default.
class PointsCategoryCard extends StatelessWidget {
  const PointsCategoryCard({
    super.key,
    required this.points,
    required this.selectedCategory,
    required this.onCategoryChanged,
    this.availableSports = const [],
    this.pointsError,
  });

  final int points;
  final String selectedCategory;
  final ValueChanged<String> onCategoryChanged;
  final List<String> availableSports;
  final String? pointsError;

  static const List<String> _fallbackSports = [
    'Futsal',
    'Badminton',
    'Basket',
    'Volleyball',
  ];

  static IconData iconForSport(String sport) {
    final lower = sport.toLowerCase().trim();
    if (lower == 'semua') return Icons.grid_view_rounded;
    if (lower.contains('futsal') ||
        lower.contains('sepak') ||
        lower.contains('soccer')) {
      return Icons.sports_soccer_rounded;
    }
    if (lower.contains('badminton') || lower.contains('bulu tangkis')) {
      return Icons.sports_tennis_rounded;
    }
    if (lower.contains('basket')) {
      return Icons.sports_basketball_rounded;
    }
    if (lower.contains('volley') || lower.contains('voli')) {
      return Icons.sports_volleyball_rounded;
    }
    if (lower.contains('tenis') ||
        lower.contains('tennis') ||
        lower.contains('padel')) {
      return Icons.sports_baseball_rounded;
    }
    if (lower.contains('golf')) {
      return Icons.sports_golf_rounded;
    }
    if (lower.contains('renang') || lower.contains('swim')) {
      return Icons.pool_rounded;
    }
    if (lower.contains('gym') || lower.contains('fitness')) {
      return Icons.fitness_center_rounded;
    }
    return Icons.sports_rounded;
  }

  List<(String, IconData, String)> _buildCategories() {
    final seen = <String>{'semua'};
    final items = <(String, IconData, String)>[
      ('Semua', Icons.grid_view_rounded, 'Semua'),
    ];

    final source = availableSports.isNotEmpty
        ? availableSports
        : _fallbackSports;

    for (final raw in source) {
      final clean = raw.trim();
      if (clean.isEmpty) continue;
      final key = clean.toLowerCase();
      if (seen.contains(key)) continue;
      seen.add(key);
      items.add((clean, iconForSport(clean), clean));
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildCategories();

    return SizedBox(
      height: 88,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final category = items[index];
          final isSelected =
              category.$1.toLowerCase() == selectedCategory.toLowerCase();

          return Semantics(
            label: 'Kategori ${category.$3}',
            button: true,
            selected: isSelected,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                if (isSelected && category.$1 != 'Semua') {
                  onCategoryChanged('Semua');
                } else {
                  onCategoryChanged(category.$1);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: 84,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.primary : AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isSelected ? AppColors.primary : AppColors.border,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.24),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : AppShadows.subtle,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.white.withValues(alpha: 0.18)
                            : AppColors.lightGreen,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        category.$2,
                        color: isSelected ? Colors.white : AppColors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      category.$3,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color:
                            isSelected ? Colors.white : AppColors.textPrimary,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
