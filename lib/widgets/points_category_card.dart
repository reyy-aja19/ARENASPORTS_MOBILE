import 'package:flutter/material.dart';

/// Satu kartu ringkas yang menggabungkan filter kategori olahraga dan saldo poin.
class PointsCategoryCard extends StatelessWidget {
  const PointsCategoryCard({
    super.key,
    required this.points,
    required this.selectedCategory,
    required this.onCategoryChanged,
    this.pointsError,
  });

  final int points;
  final String selectedCategory;
  final ValueChanged<String> onCategoryChanged;
  final String? pointsError;

  static const categories = [
    ('Semua', Icons.sports, 'Semua Olahraga'),
    ('Futsal', Icons.sports_soccer, 'Futsal'),
    ('Badminton', Icons.sports_tennis, 'Badminton'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: categories.map((category) {
                final isSelected = category.$1 == selectedCategory;
                return Semantics(
                  label: 'Kategori ${category.$3}',
                  button: true,
                  selected: isSelected,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      // Tap filter aktif untuk membatalkan pilihan (kembali ke Semua).
                      if (isSelected && category.$1 != 'Semua') {
                        onCategoryChanged('Semua');
                      } else {
                        onCategoryChanged(category.$1);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF00A32A)
                                  : const Color(0xFFF5F7FA),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              category.$2,
                              color: isSelected ? Colors.white : Colors.black87,
                              size: 24,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            category.$3,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                              color: isSelected ? const Color(0xFF00A32A) : Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          Container(width: 1, height: 52, color: Colors.grey.shade200),
          const SizedBox(width: 12),
          Tooltip(
            message: pointsError ?? 'Total poin kamu',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.monetization_on_rounded,
                  color: Color(0xFFFFB300),
                  size: 28,
                ),
                const SizedBox(width: 6),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$points',
                      style: const TextStyle(
                        color: Color(0xFF1E2A2B),
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                    Text(
                      pointsError == null ? 'POIN' : 'LOGIN',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
