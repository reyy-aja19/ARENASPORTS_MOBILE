import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screens/chatbot_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/areno_logo.dart';

/// Tombol floating ArenaSports AI (logo robot) di kanan bawah layar,
/// dilengkapi greeting bubble yang ramah dan otomatis meredup agar tidak mengganggu.
class ArenoChatbotButton extends StatefulWidget {
  const ArenoChatbotButton({
    super.key,
    this.showGreeting = true,
  });

  final bool showGreeting;

  @override
  State<ArenoChatbotButton> createState() => _ArenoChatbotButtonState();
}

class _ArenoChatbotButtonState extends State<ArenoChatbotButton> {
  static bool _greetingDismissedForSession = false;
  bool _greetingVisible = false;
  Timer? _autoHideTimer;

  @override
  void initState() {
    super.initState();
    if (widget.showGreeting && !_greetingDismissedForSession) {
      _greetingVisible = true;
      _scheduleAutoHide();
    }
  }

  @override
  void didUpdateWidget(covariant ArenoChatbotButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.showGreeting && _greetingVisible) {
      setState(() => _greetingVisible = false);
      _autoHideTimer?.cancel();
    } else if (widget.showGreeting &&
        !oldWidget.showGreeting &&
        !_greetingDismissedForSession) {
      setState(() => _greetingVisible = true);
      _scheduleAutoHide();
    }
  }

  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    _autoHideTimer = Timer(const Duration(seconds: 7), () {
      if (!mounted) return;
      _dismissGreeting();
    });
  }

  void _dismissGreeting() {
    _greetingDismissedForSession = true;
    _autoHideTimer?.cancel();
    if (mounted && _greetingVisible) {
      setState(() => _greetingVisible = false);
    }
  }

  void _openChatbot() {
    _dismissGreeting();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ChatbotScreen()),
    );
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      left: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: animation,
                  alignment: Alignment.bottomRight,
                  child: child,
                ),
              );
            },
            child: (_greetingVisible && widget.showGreeting)
                ? Padding(
                    key: const ValueKey('greeting_bubble'),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _openChatbot,
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 224),
                          padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(16),
                              topRight: Radius.circular(16),
                              bottomLeft: Radius.circular(16),
                              bottomRight: Radius.circular(4),
                            ),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.18),
                            ),
                            boxShadow: AppShadows.soft,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Flexible(
                                child: Text(
                                  'Halo! Ada yang bisa saya bantu hari ini? 😊',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                    height: 1.32,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: _dismissGreeting,
                                behavior: HitTestBehavior.opaque,
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Semantics(
            button: true,
            label: 'Buka ArenaSports AI Assistant',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _openChatbot,
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.secondary, AppColors.primary],
                    ),
                    border: Border.all(color: Colors.white, width: 2.2),
                    boxShadow: AppShadows.floating,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      const ArenoLogo(size: 38, animate: true),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: const Color(0xFF34D399),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.6),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
