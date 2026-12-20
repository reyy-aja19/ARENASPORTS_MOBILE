import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../services/api_client.dart';
import '../services/auth_api.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  bool _isLoading = false;

  static final RegExp _gmailPattern = RegExp(r'^[^@\s]+@gmail\.com$');

  bool _isGmail(String value) => _gmailPattern.hasMatch(value.trim());

  Future<void> _handleRegister() async {
    final String name = _nameController.text.trim();
    final String email = _emailController.text.trim().toLowerCase();
    final String phone = _phoneController.text.trim();
    final String password = _passwordController.text.trim();
    final String confirm = _confirmController.text.trim();

    if (name.isEmpty || email.isEmpty || password.isEmpty) {
      _showSnackBar("Nama, email, dan password wajib diisi!", Colors.orange);
      return;
    }

    if (!_isGmail(email)) {
      _showSnackBar(
        "Email harus menggunakan @gmail.com yang valid. Contoh: nama@gmail.com",
        Colors.orange,
      );
      return;
    }

    if (password.length < 8) {
      _showSnackBar("Password minimal 8 karakter!", Colors.orange);
      return;
    }

    if (password != confirm) {
      _showSnackBar("Konfirmasi password tidak sama.", Colors.orange);
      return;
    }

    setState(() => _isLoading = true);
    try {
      await AuthApi.register(
        name: name,
        email: email,
        phone: phone,
        password: password,
      );

      if (mounted) {
        Navigator.pushReplacementNamed(context, '/success_auth');
      }
    } on ApiException catch (e) {
      _showSnackBar(_friendlyRegisterError(e), Colors.red);
    } catch (e) {
      _showSnackBar("Gagal mendaftar: $e", Colors.red);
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
            'BUAT AKUN BARU',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
              color: AppColors.primary,
            ),
          ),
          SizedBox(height: 10),
          Text(
            'Daftar ArenaSports',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: context.appColors.textPrimary,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Buat akun dan mulai pengalaman olahraga yang lebih mudah.',
            style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
          ),
          const SizedBox(height: 26),
          _styledField(
            label: 'Nama Lengkap',
            controller: _nameController,
            icon: Icons.person_outline_rounded,
          ),
          const SizedBox(height: 14),
          _styledField(
            label: 'Email',
            controller: _emailController,
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 14),
          _styledField(
            label: 'Nomor HP (opsional)',
            controller: _phoneController,
            icon: Icons.phone_android_rounded,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 14),
          _styledField(
            label: 'Password (minimal 8 karakter)',
            controller: _passwordController,
            icon: Icons.lock_outline_rounded,
            isPassword: true,
          ),
          const SizedBox(height: 14),
          _styledField(
            label: 'Konfirmasi Password',
            controller: _confirmController,
            icon: Icons.lock_outline_rounded,
            isPassword: true,
          ),
          const SizedBox(height: 20),
          _primaryButton(
            label: 'KONFIRMASI',
            onPressed: _handleRegister,
            enabled: !_isLoading,
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text(
              'atau daftar dengan',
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
                'Sudah punya akun? ',
                style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
              ),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: const Text(
                  'Masuk',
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

  Widget _styledField({
    required String label,
    required TextEditingController controller,
    required IconData icon,
    bool isPassword = false,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: controller,
      obscureText: isPassword,
      keyboardType: keyboardType,
      style: TextStyle(
        color: context.appColors.textPrimary,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: context.appColors.textSecondary, fontSize: 13),
        prefixIcon: Icon(icon, size: 20, color: context.appColors.textSecondary),
        filled: true,
        fillColor: context.appColors.surfaceMuted,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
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
      onPressed: _isLoading ? null : _handleGoogleRegister,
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
            'Daftar Dengan Google',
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

  // --- DAFTAR GOOGLE ---
  Future<void> _handleGoogleRegister() async {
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
        throw const ApiException('Token Google tidak tersedia.');
      }
      await AuthApi.loginWithGoogle(idToken);
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      }
    } on ApiException catch (e) {
      _showSnackBar(e.message, Colors.red);
    } catch (e) {
      _showSnackBar("Gagal Daftar Google: $e", Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _friendlyRegisterError(ApiException error) {
    final message = error.message.toLowerCase();
    if (message.contains('email has already been taken') ||
        message.contains('email sudah') ||
        message.contains('sudah digunakan') && message.contains('email')) {
      return 'Email sudah digunakan. Silakan login atau gunakan email lain.';
    }
    if (message.contains('nomor whatsapp sudah digunakan') ||
        message.contains('phone has already been taken')) {
      return 'Nomor HP sudah digunakan akun lain.';
    }
    if (message.contains('email') &&
        (message.contains('format') || message.contains('valid'))) {
      return 'Email harus menggunakan @gmail.com yang valid.';
    }
    return error.message;
  }

  void _showSnackBar(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }
}

