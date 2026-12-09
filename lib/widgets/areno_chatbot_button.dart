import 'package:flutter/material.dart';

import '../widgets/areno_logo.dart';
import '../screens/chatbot_screen.dart';

/// Tombol floating Areno (logo robot) di kanan bawah setiap halaman,
/// di atas bottom navigation bar.
class ArenoChatbotButton extends StatelessWidget {
  const ArenoChatbotButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(36),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ChatbotScreen()),
          );
        },
        child: Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const ArenoLogo(size: 60, animate: true),
        ),
      ),
    );
  }
}
