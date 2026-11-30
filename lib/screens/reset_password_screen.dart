import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/auth_api.dart';

class ResetPasswordScreen extends StatefulWidget {
  final String? initialEmail;
  final String? initialToken;

  const ResetPasswordScreen({
    super.key,
    this.initialEmail,
    this.initialToken,
  });

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  late final TextEditingController emailController;
  late final TextEditingController tokenController;
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();

  bool _showPassword = false;
  bool _showConfirmPassword = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    emailController = TextEditingController(text: widget.initialEmail ?? '');
    tokenController = TextEditingController(text: widget.initialToken ?? '');
  }

  @override
  void dispose() {
    emailController.dispose();
    tokenController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    super.dispose();
  }

  String _extractToken(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return value;

    final uri = Uri.tryParse(value);
    if (uri != null && (uri.hasScheme || value.contains('/reset-password/'))) {
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      final idx = segments.indexOf('reset-password');
      if (idx != -1 && idx + 1 < segments.length) {
        return segments[idx + 1];
      }
      final tokenParam = uri.queryParameters['token'];
      if (tokenParam != null && tokenParam.trim().isNotEmpty) {
        return tokenParam.trim();
      }
    }

    return value;
  }

  void _syncTokenFromInput() {
    final extracted = _extractToken(tokenController.text);
    if (extracted != tokenController.text.trim()) {
      tokenController.text = extracted;
      tokenController.selection = TextSelection.fromPosition(
        TextPosition(offset: tokenController.text.length),
      );
    }
  }

  Future<void> _submit() async {
    _syncTokenFromInput();
    final email = emailController.text.trim().toLowerCase();
    final token = tokenController.text.trim();
    final password = passwordController.text;
    final confirm = confirmPasswordController.text;

    if (email.isEmpty || !email.contains('@')) {
      _showSnackBar('Email tidak valid.', Colors.red);
      return;
    }
    if (token.isEmpty) {
      _showSnackBar('Token reset password wajib diisi.', Colors.red);
      return;
    }
    if (password.length < 8) {
      _showSnackBar('Password baru minimal 8 karakter.', Colors.red);
      return;
    }
    if (password != confirm) {
      _showSnackBar('Konfirmasi password tidak cocok.', Colors.red);
      return;
    }

    setState(() => _isSaving = true);
    try {
      await AuthApi.resetPassword(
        token: token,
        email: email,
        password: password,
      );
      if (!mounted) return;
      _showSnackBar(
        'Password berhasil direset. Silakan login dengan password baru.',
        const Color(0xFF00A32A),
      );
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(
        e is ApiException ? e.message : 'Gagal mereset password: $e',
        Colors.red,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showSnackBar(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(title: const Text('Reset Password')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF7EE),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.mark_email_read_outlined, color: Color(0xFF00A32A), size: 26),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Reset password akun Anda',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          SizedBox(height: 5),
                          Text(
                            'Masukkan email, token/link dari email reset, dan password baru. Token bisa ditempel sebagai URL lengkap.',
                            style: TextStyle(color: Color(0xFF53635A), height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(
                        labelText: 'Email',
                        prefixIcon: const Icon(Icons.email_outlined),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: tokenController,
                      decoration: InputDecoration(
                        labelText: 'Token / Link Reset',
                        hintText: 'Tempel token atau URL dari email',
                        prefixIcon: const Icon(Icons.vpn_key_outlined),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onChanged: (_) {
                        // Allow pasting full URL; extraction happens on submit.
                      },
                    ),
                    const SizedBox(height: 16),
                    _passwordField(
                      controller: passwordController,
                      label: 'Password Baru',
                      visible: _showPassword,
                      onToggle: () => setState(() => _showPassword = !_showPassword),
                    ),
                    const SizedBox(height: 16),
                    _passwordField(
                      controller: confirmPasswordController,
                      label: 'Konfirmasi Password Baru',
                      visible: _showConfirmPassword,
                      onToggle: () => setState(() => _showConfirmPassword = !_showConfirmPassword),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: _isSaving ? null : _submit,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.lock_reset),
                        label: Text(_isSaving ? 'Memproses...' : 'Reset Password'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00A32A),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required bool visible,
    required VoidCallback onToggle,
  }) {
    return TextField(
      controller: controller,
      obscureText: !visible,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline),
        suffixIcon: IconButton(
          tooltip: visible ? 'Sembunyikan password' : 'Tampilkan password',
          onPressed: onToggle,
          icon: Icon(visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
