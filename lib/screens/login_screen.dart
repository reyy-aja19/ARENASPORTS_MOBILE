import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../services/api_client.dart';
import '../services/auth_api.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _passwordVisible = false;
  String? _passwordError;

  void _validatePassword(String value) {
    final password = value.trim();
    setState(() {
      if (password.isEmpty) {
        _passwordError = null;
      } else if (password.length < 8) {
        _passwordError = 'Minimal 8 karakter';
      } else {
        _passwordError = null;
      }
    });
  }

  static final RegExp _gmailPattern = RegExp(r'^[^@\s]+@gmail\.com$');
  static final RegExp _phonePattern = RegExp(r'^\+?[0-9][0-9\s-]{6,}$');

  bool _isGmail(String value) => _gmailPattern.hasMatch(value.trim());

  bool _isPhone(String value) => _phonePattern.hasMatch(value.trim());

  bool _looksLikeEmailWithoutAt(String value) {
    final v = value.trim();
    if (v.isEmpty || v.contains('@')) return false;
    // Jika mengandung huruf/titik/underscore, kemungkinan user maksud input email tapi lupa '@'.
    final hasLetter = RegExp(r'[a-zA-Z]').hasMatch(v);
    final hasEmailLikeChar = v.contains('.') || v.contains('_');
    final isPhoneLike = RegExp(r'^[+0-9\s-]+$').hasMatch(v);
    return (hasLetter || hasEmailLikeChar) && !isPhoneLike;
  }

  Future<void> _showEmailAtWarning() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.alternate_email_rounded, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Email belum lengkap',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: const Text(
          'Alamat email harus menggunakan simbol "@".\nContoh: nama@email.com',
          style: TextStyle(height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'OK',
              style: TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Kembali ke layar pemanggil agar state guest langsung diperbarui, atau
  /// buka home baru bila login dibuka sebagai satu-satunya route.
  void _finishAuth() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(true);
    } else {
      navigator.pushNamedAndRemoveUntil('/home', (route) => false);
    }
  }

  // --- LOGIN EMAIL / NOMOR HP ---
  Future<void> _handleLoginManual() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showSnackBar("Email/nomor HP dan password wajib diisi!", Colors.orange);
      return;
    }

    if (_looksLikeEmailWithoutAt(email)) {
      await _showEmailAtWarning();
      return;
    }

    // Email wajib Gmail; nomor HP tetap diizinkan.
    final hasAt = email.contains('@');
    if (hasAt && !_isGmail(email)) {
      _showSnackBar(
        'Email harus menggunakan alamat @gmail.com. Contoh: nama@gmail.com',
        Colors.red,
      );
      return;
    }
    if (!hasAt && !_isPhone(email)) {
      _showSnackBar(
        'Masukkan nomor HP yang valid atau email @gmail.com.',
        Colors.orange,
      );
      return;
    }

    if (password.length < 8) {
      setState(() => _passwordError = 'Minimal 8 karakter');
      return;
    }

    setState(() => _isLoading = true);

    try {
      await AuthApi.login(
        identifier: hasAt ? email.toLowerCase() : email,
        password: password,
      );
      if (mounted) {
        _finishAuth();
      }
    } on ApiException catch (e) {
      _showSnackBar(e.message, Colors.red);
    } catch (e) {
      _showSnackBar("Login gagal: $e", Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // --- LOGIN GOOGLE (tukar Firebase ID token dengan token API) ---
  Future<void> _handleGoogleSignIn() async {
    setState(() => _isLoading = true);
    try {
      final GoogleSignIn googleSignIn = GoogleSignIn(
        serverClientId:
            '844099394384-tk6tsrvnppuvuafu4eshqfhq2m1hl9eu.apps.googleusercontent.com',
      );

      if (await googleSignIn.isSignedIn()) {
        await googleSignIn.signOut();
      }

      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) return;

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final userCredential = await FirebaseAuth.instance.signInWithCredential(
        credential,
      );
      final idToken = await userCredential.user?.getIdToken(true);
      if (idToken == null || idToken.isEmpty) {
        throw const ApiException('Token Google tidak tersedia. Coba lagi.');
      }

      await AuthApi.loginWithGoogle(idToken);

      if (mounted) {
        _finishAuth();
      }
    } on ApiException catch (e) {
      _showSnackBar(e.message, Colors.red);
    } catch (e) {
      _showSnackBar("Gagal Login Google: $e", Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // --- BUILD: background gradasi + card putih bersih ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.primary, AppColors.darkGreen],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/images/arenasports_icon.png',
                        width: 140,
                        height: 64,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'ARENASPORTS',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.appColors.surface,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'FIND YOUR GAME',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFFA5EFBF),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _buildCard(),
                const SizedBox(height: 40),
              ],
            ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SELAMAT DATANG KEMBALI',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
              color: AppColors.primary,
            ),
          ),
          SizedBox(height: 10),
          Text(
            'Masuk ke akunmu',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: context.appColors.textPrimary,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Lanjutkan perjalanan olahraga bersama ArenaSports.',
            style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
          ),
          const SizedBox(height: 20),
          _buildPasswordTab(),
          const SizedBox(height: 20),
          const Center(
            child: Text(
              'atau lanjutkan dengan',
              style: TextStyle(
                color: Color(0xFF9CA3AF),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 14),
          _googleButton(),
          const SizedBox(height: 26),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Belum punya akun? ',
                style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
              ),
              GestureDetector(
                onTap: () => Navigator.pushNamed(context, '/register'),
                child: const Text(
                  'Daftar Sekarang',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPasswordTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _styledField(
          label: 'Email / No. HP',
          controller: _emailController,
          icon: Icons.alternate_email_rounded,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 14),
        _styledField(
          label: 'Masukkan Password',
          controller: _passwordController,
          icon: Icons.lock_rounded,
          isPassword: true,
          showSuffix: true,
          errorText: _passwordError,
          onChanged: _validatePassword,
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _isLoading
                ? null
                : () => Navigator.pushNamed(context, '/forgot-password'),
            child: const Text(
              'Lupa Password?',
              style: TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _primaryButton(
          label: 'LOGIN',
          onPressed: _handleLoginManual,
          enabled: !_isLoading,
        ),
      ],
    );
  }

  Widget _styledField({
    required String label,
    required TextEditingController controller,
    required IconData icon,
    bool isPassword = false,
    bool showSuffix = false,
    TextInputType keyboardType = TextInputType.text,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    final hasError = errorText != null && errorText.isNotEmpty;
    return TextField(
      controller: controller,
      obscureText: isPassword && !_passwordVisible,
      keyboardType: keyboardType,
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
        errorStyle: const TextStyle(
          color: Color(0xFFDC2626),
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        prefixIcon: Icon(
          icon,
          size: 20,
          color: hasError ? const Color(0xFFDC2626) : const Color(0xFF9CA3AF),
        ),
        filled: true,
        fillColor: hasError ? const Color(0xFFFEF2F2) : const Color(0xFFF3F4F6),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: hasError
              ? const BorderSide(color: Color(0xFFDC2626), width: 1)
              : BorderSide.none,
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
          borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5),
        ),
        suffixIcon: showSuffix && isPassword
            ? IconButton(
                icon: Icon(
                  _passwordVisible
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                  color: hasError
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF9CA3AF),
                ),
                onPressed: () =>
                    setState(() => _passwordVisible = !_passwordVisible),
              )
            : null,
      ),
    );
  }

  Widget _primaryButton({
    required String label,
    required VoidCallback onPressed,
    bool enabled = true,
  }) {
    return ElevatedButton(
      onPressed: enabled ? onPressed : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        minimumSize: Size(double.infinity, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 16,
          color: context.appColors.surface,
        ),
      ),
    );
  }

  Widget _googleButton() {
    return OutlinedButton(
      onPressed: _isLoading ? null : _handleGoogleSignIn,
      style: OutlinedButton.styleFrom(
        minimumSize: Size(double.infinity, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: context.appColors.border),
        backgroundColor: context.appColors.surface,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SvgPicture.asset(
            'assets/images/logo_google.svg',
            height: 24,
            width: 24,
          ),
          const SizedBox(width: 10),
          const Text(
            'Masuk Dengan Google',
            style: TextStyle(
              color: Colors.black87,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  void _showSnackBar(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}

