import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'app_ui.dart';

class GuestAccessOverlay extends StatelessWidget {
  final bool isGuest;
  final Widget child;
  final String message;

  const GuestAccessOverlay({
    super.key,
    required this.isGuest,
    required this.child,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    if (!isGuest) return child;

    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: IgnorePointer(child: child),
        ),
        ColoredBox(color: Colors.white.withValues(alpha: 0.55)),
        Center(
          child: Container(
            constraints: BoxConstraints(maxWidth: 340),
            margin: EdgeInsets.all(24),
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.appColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.appColors.border),
              boxShadow: AppShadows.soft,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: context.appColors.lightGreen,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 28,
                    color: AppColors.primary,
                  ),
                ),
                SizedBox(height: 14),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: context.appColors.textPrimary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                AppPrimaryButton(
                  label: 'Login',
                  icon: Icons.login_rounded,
                  height: 46,
                  onPressed: () => Navigator.pushNamed(context, '/login'),
                ),
                const SizedBox(height: 10),
                AppSecondaryButton(
                  label: 'Daftar',
                  icon: Icons.person_add_alt_1_rounded,
                  height: 46,
                  onPressed: () => Navigator.pushNamed(context, '/register'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
