import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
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
  int _loginMode = 0; // 0 = password, 1 = WhatsApp OTP

  final TextEditingController _waPhoneController = TextEditingController();
  final TextEditingController _waOtpController = TextEditingController();
  String? _waOtpToken;
  bool _waOtpSent = false;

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

  // --- LOGIN EMAIL / NOMOR HP ---
  Future<void> _handleLoginManual() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showSnackBar("Email/nomor HP dan password wajib diisi!", Colors.orange);
      return;
    }

    if (password.length < 8) {
      setState(() => _passwordError = 'Minimal 8 karakter');
      return;
    }

    setState(() => _isLoading = true);

    try {
      await AuthApi.login(identifier: email, password: password);
      if (mounted) {
        Navigator.pushReplacementNamed(context, '/home');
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
        Navigator.pushReplacementNamed(context, '/home');
      }
    } on ApiException catch (e) {
      _showSnackBar(e.message, Colors.red);
    } catch (e) {
      _showSnackBar("Gagal Login Google: $e", Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // --- LOGIN WHATSAPP (OTP) INLINE ---
  Future<void> _handleSendWhatsAppOtp() async {
    final phone = _waPhoneController.text.trim();
    if (phone.isEmpty) {
      _showSnackBar('Nomor WhatsApp wajib diisi.', Colors.orange);
      return;
    }

    setState(() => _isLoading = true);
    try {
      final data = await AuthApi.requestWhatsAppOtp(phone: phone);
      final otpToken = data['otp_token']?.toString();
      if (otpToken == null || otpToken.isEmpty) {
        _showSnackBar('Kode OTP gagal dibuat oleh server.', Colors.red);
        return;
      }
      if (!mounted) return;
      setState(() {
        _waOtpToken = otpToken;
        _waOtpSent = true;
        _waOtpController.clear();
      });
      _showSnackBar('Kode OTP telah dikirim ke WhatsApp Anda.', Colors.green);
    } on ApiException catch (e) {
      _showSnackBar(e.message, Colors.red);
    } catch (e) {
      _showSnackBar('Gagal mengirim OTP: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleVerifyWhatsAppOtp() async {
    final otpToken = _waOtpToken;
    final otp = _waOtpController.text.trim();
    if (otpToken == null || otpToken.isEmpty) {
      _showSnackBar('Silakan minta kode OTP terlebih dahulu.', Colors.orange);
      return;
    }
    if (otp.length != 6) {
      _showSnackBar('Masukkan kode OTP 6 digit.', Colors.orange);
      return;
    }

    setState(() => _isLoading = true);
    try {
      await AuthApi.verifyWhatsAppOtp(otpToken: otpToken, otp: otp);
      if (mounted) Navigator.pushReplacementNamed(context, '/home');
    } on ApiException catch (e) {
      _showSnackBar(e.message, Colors.red);
    } catch (e) {
      _showSnackBar('Verifikasi gagal: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _resetWhatsAppFlow() {
    setState(() {
      _waOtpSent = false;
      _waOtpToken = null;
      _waOtpController.clear();
    });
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
            colors: [Color(0xFF166534), Color(0xFF052E1A)],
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
                    const Text(
                      'ARENASPORTS',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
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
        color: Colors.white,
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
          const Text(
            'SELAMAT DATANG KEMBALI',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
              color: Color(0xFF2F855A),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Masuk ke akunmu',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E2A2B),
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Lanjutkan perjalanan olahraga bersama ArenaSports.',
            style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
          ),
          const SizedBox(height: 20),
          _buildLoginModeToggle(),
          const SizedBox(height: 20),
          if (_loginMode == 0) _buildPasswordTab() else _buildWhatsAppTab(),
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
                    color: Color(0xFF00A32A),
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

  Widget _buildLoginModeToggle() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildModeButton(
              index: 0,
              label: 'Password',
              iconWidget: (selected) => Icon(
                Icons.lock_outline_rounded,
                size: 17,
                color: selected ? const Color(0xFF00A32A) : const Color(0xFF6B7280),
              ),
            ),
          ),
          Expanded(
            child: _buildModeButton(
              index: 1,
              label: 'WhatsApp OTP',
              iconWidget: (selected) => FaIcon(
                FontAwesomeIcons.whatsapp,
                size: 15,
                color: selected ? const Color(0xFF25D366) : const Color(0xFF6B7280),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeButton({
    required int index,
    required String label,
    required Widget Function(bool selected) iconWidget,
  }) {
    final selected = _loginMode == index;
    return GestureDetector(
      onTap: _isLoading ? null : () => setState(() => _loginMode = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            iconWidget(selected),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? const Color(0xFF1E2A2B) : const Color(0xFF6B7280),
                ),
              ),
            ),
          ],
        ),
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
            onPressed: _isLoading ? null : () => Navigator.pushNamed(context, '/forgot-password'),
            child: const Text(
              'Lupa Password?',
              style: TextStyle(color: Color(0xFF00A32A), fontWeight: FontWeight.w600),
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

  Widget _buildWhatsAppTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Masuk cepat tanpa password menggunakan kode OTP WhatsApp.',
          style: TextStyle(color: Color(0xFF6B7280), fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 16),
        _styledField(
          label: 'Nomor WhatsApp',
          controller: _waPhoneController,
          icon: Icons.phone_android_rounded,
          keyboardType: TextInputType.phone,
        ),
        if (_waOtpSent) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _waOtpController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            style: const TextStyle(
              color: Color(0xFF1E2A2B),
              fontWeight: FontWeight.w600,
              fontSize: 15,
              letterSpacing: 2,
            ),
            decoration: InputDecoration(
              labelText: 'Kode OTP 6 digit',
              counterText: '',
              labelStyle: const TextStyle(color: Color(0xFF6B7280), fontSize: 13),
              prefixIcon: const Icon(Icons.sms_outlined, size: 20, color: Color(0xFF9CA3AF)),
              filled: true,
              fillColor: const Color(0xFFF3F4F6),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF25D366), width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _isLoading ? null : _resetWhatsAppFlow,
              child: const Text(
                'Ubah nomor?',
                style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w600, fontSize: 12),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _primaryButton(
            label: 'VERIFIKASI OTP',
            onPressed: _handleVerifyWhatsAppOtp,
            enabled: !_isLoading,
          ),
        ] else ...[
          const SizedBox(height: 18),
          _primaryButton(
            label: 'KIRIM OTP WHATSAPP',
            onPressed: _handleSendWhatsAppOtp,
            enabled: !_isLoading,
          ),
        ],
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
      style: const TextStyle(
        color: Color(0xFF1E2A2B),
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
            color: hasError ? const Color(0xFFDC2626) : const Color(0xFF00A32A),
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
                  color: hasError ? const Color(0xFFDC2626) : const Color(0xFF9CA3AF),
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
        backgroundColor: const Color(0xFF00A32A),
        minimumSize: const Size(double.infinity, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 16,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _googleButton() {
    return OutlinedButton(
      onPressed: _isLoading ? null : _handleGoogleSignIn,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: Colors.grey.shade300),
        backgroundColor: Colors.white,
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
    _waPhoneController.dispose();
    _waOtpController.dispose();
    super.dispose();
  }
}
