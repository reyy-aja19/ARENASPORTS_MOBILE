import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Ikon yang mewakili nama fasilitas dari API.
///
/// Nama fasilitas bebas diisi oleh pengelola venue, jadi pencocokan dilakukan
/// dengan kata kunci agar tetap dapat ikon yang masuk akal.
IconData facilityIconFor(String facility) {
  final value = facility.toLowerCase().trim();
  bool hasAny(List<String> keywords) =>
      keywords.any((keyword) => value.contains(keyword));

  if (hasAny(['toilet', 'wc', 'kamar mandi', 'restroom'])) {
    return Icons.wc_rounded;
  }
  if (hasAny(['parkir', 'parking'])) {
    return Icons.local_parking_rounded;
  }
  if (hasAny(['ruang ganti', 'ganti', 'loker', 'locker'])) {
    return Icons.checkroom_rounded;
  }
  if (hasAny(['wifi', 'wi-fi', 'internet'])) {
    return Icons.wifi_rounded;
  }
  if (hasAny(['kantin', 'kafe', 'cafe', 'makan', 'food'])) {
    return Icons.restaurant_rounded;
  }
  if (hasAny(['mushola', 'musala', 'ibadah', 'prayer'])) {
    return Icons.mosque_rounded;
  }
  if (value.split(RegExp(r'\s+')).contains('ac') ||
      hasAny(['pendingin', 'air conditioner'])) {
    return Icons.ac_unit_rounded;
  }
  if (hasAny(['shower', 'pancuran', 'mandi'])) {
    return Icons.shower_rounded;
  }
  if (hasAny(['kolam', 'renang', 'pool'])) {
    return Icons.pool_rounded;
  }
  if (hasAny(['tribun', 'penonton', 'kursi'])) {
    return Icons.event_seat_rounded;
  }
  if (hasAny(['lampu', 'lighting', 'pencahayaan'])) {
    return Icons.lightbulb_outline_rounded;
  }
  if (hasAny(['keamanan', 'security', 'satpam'])) {
    return Icons.security_rounded;
  }
  if (hasAny(['p3k', 'medis', 'kesehatan', 'first aid'])) {
    return Icons.medical_services_outlined;
  }
  if (hasAny(['minum', 'air', 'drink'])) {
    return Icons.local_drink_rounded;
  }
  if (hasAny(['motor', 'ojek'])) {
    return Icons.two_wheeler_rounded;
  }
  if (hasAny(['charging', 'cas', 'listrik'])) {
    return Icons.ev_station_rounded;
  }
  if (hasAny(['disabilitas', 'disable', 'akses'])) {
    return Icons.accessible_rounded;
  }
  if (hasAny(['sound', 'speaker', 'audio'])) {
    return Icons.campaign_rounded;
  }
  if (hasAny(['sampah'])) {
    return Icons.delete_outline_rounded;
  }
  if (hasAny(['tunggu', 'waiting'])) {
    return Icons.chair_alt_rounded;
  }
  if (hasAny(['masker', 'protokol'])) {
    return Icons.masks_rounded;
  }
  return Icons.check_circle_outline_rounded;
}

/// Satu item fasilitas dengan ikon di dalam lingkaran dan label di bawahnya.
class FacilityBadge extends StatelessWidget {
  const FacilityBadge({
    super.key,
    required this.name,
    this.accentColor = AppColors.primary,
    this.size = 60,
  });

  final String name;
  final Color accentColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 70,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.appColors.surface,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFE7ECE9)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(
              facilityIconFor(name),
              size: size * 0.45,
              color: accentColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
        ],
      ),
    );
  }
}

