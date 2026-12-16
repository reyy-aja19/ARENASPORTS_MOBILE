import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

class ArenaNavItem {
  const ArenaNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.isCenter = false,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isCenter;
}

/// Bottom navigation bar standar ArenaSports:
/// bar putih mengambang dengan sudut atas membulat, tab aktif hijau,
/// dan tombol aksi tengah berbentuk lingkaran (ikon bola).
class ArenaBottomNavBar extends StatelessWidget {
  const ArenaBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.items = defaultItems,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<ArenaNavItem> items;

  static const List<ArenaNavItem> defaultItems = [
    ArenaNavItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Beranda',
    ),
    ArenaNavItem(
      icon: Icons.calendar_month_outlined,
      activeIcon: Icons.calendar_month_rounded,
      label: 'Booking',
    ),
    ArenaNavItem(
      icon: Icons.sports_soccer_outlined,
      activeIcon: Icons.sports_soccer,
      label: 'Match',
      isCenter: true,
    ),
    ArenaNavItem(
      icon: Icons.confirmation_number_outlined,
      activeIcon: Icons.confirmation_number_rounded,
      label: 'Rewards',
    ),
    ArenaNavItem(
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      label: 'Profil',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: c.border.withValues(alpha: c.isDark ? 0.9 : 0.7),
        ),
        boxShadow: [
          BoxShadow(
            color: c.isDark
                ? Colors.black.withValues(alpha: 0.35)
                : const Color(0xFF0D2319).withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        bottom: false,
        child: SizedBox(
          height: 74,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Row(
                  children: List.generate(items.length, (index) {
                    final item = items[index];
                    return Expanded(
                      child: item.isCenter
                          ? SizedBox.shrink()
                          : _buildItem(context, index, item, currentIndex == index),
                    );
                  }),
                ),
              ),
              Positioned(
                top: -24,
                left: 0,
                right: 0,
                child: Center(child: _buildCenterButton(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int get _centerIndex =>
      items.indexWhere((item) => item.isCenter);

  Widget _buildItem(BuildContext context, int index, ArenaNavItem item, bool isSelected) {
    final c = context.appColors;
    final color = isSelected ? AppColors.primary : c.textSecondary;

    return InkWell(
      onTap: () => onTap(index),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isSelected ? item.activeIcon : item.icon,
            size: 24,
            color: color,
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              item.label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterButton(BuildContext context) {
    final index = _centerIndex;
    final isSelected = currentIndex == index;
    final item = index >= 0 ? items[index] : null;

    return Semantics(
      button: true,
      label: item?.label ?? 'Aksi',
      child: GestureDetector(
        onTap: index >= 0 ? () => onTap(index) : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedScale(
          scale: isSelected ? 1.04 : 1,
          duration: Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Container(
            width: 64,
            height: 64,
            padding: EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: context.appColors.surface,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0D2319).withValues(alpha: 0.10),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: isSelected
                    ? const LinearGradient(
                        colors: [AppColors.secondary, AppColors.darkGreen],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : const LinearGradient(
                        colors: [AppColors.primary, AppColors.darkGreen],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.32),
                    blurRadius: 16,
                    spreadRadius: 1,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Icon(
                item?.activeIcon ?? Icons.sports_soccer,
                size: 30,
                color: context.appColors.surface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
