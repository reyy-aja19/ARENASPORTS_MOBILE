import 'package:material_ui/material_ui.dart';

import '../config/api_config.dart';
import '../theme/app_theme.dart';
import 'app_network_image.dart';

/// Avatar pengguna yang tetap tampil meskipun foto belum ada atau gagal dimuat.
///
/// - Jika [url] tersedia: tampilkan foto dengan [BoxFit.cover].
/// - Jika foto kosong/null atau gagal dimuat: tampilkan maksimal 2 huruf kapital
///   inisial dari [name] / [initials] (contoh: "Raeyhan Ardiansyah" -> "RA").
/// - Jika nama juga kosong: tampilkan default user icon.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    this.url,
    required this.radius,
    this.name,
    this.initials,
    this.onTap,
    this.backgroundColor = AppColors.lightGreen,
    this.foregroundColor = AppColors.primary,
    this.borderColor,
    this.borderWidth = 2,
  });

  final String? url;
  final double radius;
  final String? name;
  final String? initials;
  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;
  final double borderWidth;

  /// Mengambil maksimal 2 huruf kapital dari nama lengkap.
  /// Contoh: "Raeyhan Ardiansyah" -> "RA", "Budi" -> "BU", "" -> "".
  static String initialsFromName(String? rawName) {
    final cleaned = (rawName ?? '').trim();
    if (cleaned.isEmpty) return '';
    final parts = cleaned
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '';
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    final word = parts.first;
    if (word.length >= 2) {
      return word.substring(0, 2).toUpperCase();
    }
    return word.toUpperCase();
  }

  String get _resolvedInitials {
    final fromName = initialsFromName(name);
    if (fromName.isNotEmpty) return fromName;
    final rawInitials = (initials ?? '').trim().toUpperCase();
    if (rawInitials.isEmpty) return '';
    return rawInitials.length > 2 ? rawInitials.substring(0, 2) : rawInitials;
  }

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    final resolved = ApiConfig.resolveMediaUrl(url);
    final label = _resolvedInitials;

    Widget fallbackAvatar() {
      return Container(
        width: size,
        height: size,
        color: backgroundColor,
        alignment: Alignment.center,
        child: label.isEmpty
            ? Icon(
                Icons.person_rounded,
                size: radius * 1.12,
                color: foregroundColor,
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: EdgeInsets.all(radius * 0.22),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: radius * 0.78,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: foregroundColor,
                    ),
                  ),
                ),
              ),
      );
    }

    Widget content;
    if (resolved == null) {
      content = fallbackAvatar();
    } else {
      content = AppNetworkImage(
        resolved,
        width: size,
        height: size,
        fit: BoxFit.cover,
        backgroundColor: backgroundColor,
        placeholder: fallbackAvatar(),
        errorWidget: fallbackAvatar(),
        fallbackIcon: Icons.person_rounded,
        fallbackIconColor: foregroundColor,
      );
    }

    Widget avatar = ClipOval(
      child: SizedBox(width: size, height: size, child: content),
    );

    if (borderColor != null) {
      avatar = Container(
        padding: EdgeInsets.all(borderWidth),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: borderColor,
        ),
        child: avatar,
      );
    }

    if (onTap == null) return avatar;

    return Semantics(
      button: true,
      label: 'Profil pengguna',
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: avatar,
      ),
    );
  }
}
