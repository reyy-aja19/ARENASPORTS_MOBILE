import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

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
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _showPassword = false;
  bool _showConfirmPassword = false;
  bool _isSaving = false;
  String? _passwordError;
  String? _confirmError;

  String get _token => (widget.initialToken ?? '').trim();
  String get _email => (widget.initialEmail ?? '').trim().toLowerCase();
  bool get _hasValidLink => _token.isNotEmpty && _email.isNotEmpty;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _validatePassword(String value) {
    setState(() {
      if (value.isEmpty) {
        _passwordError = null;
      } else if (value.length < 8) {
        _passwordError = 'Minimal 8 karakter';
      } else {
        _passwordError = null;
      }
      _validateConfirm(_confirmPasswordController.text, notify: false);
    });
  }

  void _validateConfirm(String value, {bool notify = true}) {
    final password = _passwordController.text;
    final error = value.isEmpty
        ? null
        : (value != password ? 'Konfirmasi password tidak sama' : null);
    if (notify) {
      setState(() => _confirmError = error);
    } else {
      _confirmError = error;
    }
  }

  Future<void> _submit() async {
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    if (!_hasValidLink) {
      _showSnackBar(
        'Tautan reset tidak valid. Silakan minta tautan baru dari halaman Lupa Password.',
        Colors.red,
      );
      return;
    }

    String? passwordError;
    String? confirmError;
    if (password.isEmpty) {
      passwordError = 'Password baru wajib diisi';
    } else if (password.length < 8) {
      passwordError = 'Minimal 8 karakter';
    }
    if (confirm.isEmpty) {
      confirmError = 'Konfirmasi password wajib diisi';
    } else if (confirm != password) {
      confirmError = 'Konfirmasi password tidak sama';
    }

    setState(() {
      _passwordError = passwordError;
      _confirmError = confirmError;
    });

    if (passwordError != null || confirmError != null) return;

    setState(() => _isSaving = true);
    try {
      await AuthApi.resetPassword(
        token: _token,
        email: _email,
        password: password,
      );
      if (!mounted) return;
      _showSnackBar(
        'Password berhasil direset. Silakan login dengan password baru.',
        AppColors.primary,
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
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: AppColors.primary,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Buat Password Baru',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      extendBodyBehindAppBar: true,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.primary, AppColors.darkGreen],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 24, 20, 24 + bottomInset),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - 24 - (24 + bottomInset),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 20),
                      _buildCard(),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F2D1F),
            offset: Offset(0, 8),
            blurRadius: 20,
            spreadRadius: -2,
          ),
        ],
      ),
      child: _hasValidLink ? _buildForm() : _buildInvalidLink(),
    );
  }

  Widget _buildInvalidLink() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: context.isDark
                ? const Color(0xFF33181B)
                : const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(
            Icons.link_off_rounded,
            color: context.isDark
                ? const Color(0xFFF87171)
                : const Color(0xFFDC2626),
            size: 36,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Tautan tidak valid',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: context.appColors.textPrimary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          'Tautan reset password tidak ditemukan atau sudah tidak lengkap. Silakan minta tautan baru melalui halaman Lupa Password, lalu buka tautan dari email Anda.',
          style: TextStyle(color: context.appColors.textSecondary, fontSize: 14, height: 1.6),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: () => Navigator.pushReplacementNamed(context, '/forgot-password'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: const Text(
              'Minta Tautan Baru',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
            ),
          ),
        ),
        SizedBox(height: 12),
        TextButton(
          onPressed: () => Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false),
          child: Text(
            'Kembali ke Login',
            style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: context.appColors.lightGreen,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(Icons.lock_open_rounded, color: AppColors.primary, size: 28),
        ),
        SizedBox(height: 20),
        Text(
          'Buat Password Baru',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: context.appColors.textPrimary),
        ),
        const SizedBox(height: 8),
        Text(
          'Buat password baru untuk akun $_email. Gunakan minimal 8 karakter.',
          style: const TextStyle(color: Color(0xFF6B7280), fontSize: 14, height: 1.5),
        ),
        const SizedBox(height: 24),
        _passwordField(
          controller: _passwordController,
          label: 'Password Baru',
          visible: _showPassword,
          errorText: _passwordError,
          onChanged: _validatePassword,
          onToggle: () => setState(() => _showPassword = !_showPassword),
        ),
        const SizedBox(height: 16),
        _passwordField(
          controller: _confirmPasswordController,
          label: 'Konfirmasi Password Baru',
          visible: _showConfirmPassword,
          errorText: _confirmError,
          onChanged: _validateConfirm,
          onToggle: () => setState(() => _showConfirmPassword = !_showConfirmPassword),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _isSaving ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: _isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(
                    'Simpan Password Baru',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required bool visible,
    required VoidCallback onToggle,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    final hasError = errorText != null && errorText.isNotEmpty;
    return TextField(
      controller: controller,
      obscureText: !visible,
      onChanged: onChanged,
      style: TextStyle(
        color: context.appColors.textPrimary,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: hasError ? const Color(0xFFDC2626) : const Color(0xFF6B7280),
          fontSize: 13,
        ),
        errorText: errorText,
        errorStyle: const TextStyle(color: Color(0xFFDC2626), fontSize: 12, fontWeight: FontWeight.w500),
        prefixIcon: Icon(
          Icons.lock_outline_rounded,
          size: 20,
          color: hasError ? const Color(0xFFDC2626) : const Color(0xFF9CA3AF),
        ),
        suffixIcon: IconButton(
          tooltip: visible ? 'Sembunyikan password' : 'Tampilkan password',
          onPressed: onToggle,
          icon: Icon(
            visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            color: hasError ? const Color(0xFFDC2626) : const Color(0xFF9CA3AF),
          ),
        ),
        filled: true,
        fillColor: hasError ? const Color(0xFFFEF2F2) : const Color(0xFFF3F4F6),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: hasError ? const BorderSide(color: Color(0xFFDC2626)) : BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: hasError ? const Color(0xFFDC2626) : AppColors.primary,
            width: 1.5,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDC2626)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5),
        ),
      ),
    );
  }
}

