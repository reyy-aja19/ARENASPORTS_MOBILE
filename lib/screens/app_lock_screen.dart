import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

import '../app_navigator.dart';
import '../services/api_client.dart';
import '../services/app_lock_service.dart';
import '../services/auth_api.dart';
import '../services/pin_service.dart';
import '../services/session_service.dart';

class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  static const _green = AppColors.primary;
  static const _darkGreen = Color(0xFF073B31);

  final PinService _pinService = PinService.instance;

  String _pin = '';
  int? _pinLength;
  bool _checking = false;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  bool _autoBiometricRequested = false;
  String? _error;
  String _name = '';
  DateTime? _lockedUntil;
  Timer? _lockoutTicker;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _lockoutTicker?.cancel();
    super.dispose();
  }

  Future<void> _prepare() async {
    final user = await SessionService.currentUser();
    final biometricEnabled = await _pinService.isBiometricEnabled();
    final pinLength = await _pinService.pinLength();
    final canUse = biometricEnabled
        ? await _pinService.canUseBiometrics()
        : false;
    if (!mounted) return;
    setState(() {
      _name = (user?['name'] ?? '').toString().trim();
      _biometricEnabled = biometricEnabled;
      _biometricAvailable = canUse;
      _pinLength = pinLength;
    });

    if (biometricEnabled && canUse && !_autoBiometricRequested) {
      _autoBiometricRequested = true;
      _unlockWithBiometrics();
    }
  }

  bool get _isLockedOut =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  int get _lockoutSecondsLeft {
    final until = _lockedUntil;
    if (until == null) return 0;
    final remaining = until.difference(DateTime.now()).inSeconds;
    return remaining > 0 ? remaining : 0;
  }

  void _onDigit(String digit) {
    final maxLength = _pinLength ?? 6;
    if (_checking || _isLockedOut || _pin.length >= maxLength) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
    final targetLength = _pinLength ?? 6;
    if (_pin.length == targetLength) {
      _submitPin();
    }
  }

  void _onBackspace() {
    if (_checking || _isLockedOut || _pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  Future<void> _submitPin() async {
    if (_checking || _isLockedOut) return;
    if (_pin.length < 4) {
      setState(() => _error = 'PIN minimal 4 digit.');
      return;
    }

    setState(() {
      _checking = true;
      _error = null;
    });

    try {
      final result = await _pinService.verifyPin(_pin);
      if (!mounted) return;

      switch (result.status) {
        case PinVerifyStatus.success:
          AppLockService.instance.unlock();
          return;
        case PinVerifyStatus.notSet:
          // PIN hilang (misalnya data aplikasi dibersihkan sebagian).
          AppLockService.instance.unlock();
          return;
        case PinVerifyStatus.lockedOut:
          _startLockout(result.retryAfter);
          setState(() {
            _pin = '';
            _error =
                'Terlalu banyak percobaan. Tunggu ${result.retryAfter.inSeconds} detik.';
          });
          return;
        case PinVerifyStatus.incorrect:
          setState(() {
            _pin = '';
            _error = result.attemptsLeft > 0
                ? 'PIN salah. Sisa ${result.attemptsLeft} percobaan.'
                : 'PIN salah. Coba lagi.';
          });
          return;
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _startLockout(Duration duration) {
    _lockoutTicker?.cancel();
    _lockedUntil = DateTime.now().add(duration);
    _lockoutTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (!_isLockedOut) {
        timer.cancel();
        setState(() {
          _lockedUntil = null;
          _error = null;
        });
      } else {
        setState(() {});
      }
    });
  }

  Future<void> _unlockWithBiometrics() async {
    if (_checking) return;
    final ok = await AppLockService.instance.authenticateBiometric(
      reason: 'Buka kunci ARENASPORTS',
    );
    if (!mounted) return;
    if (ok) {
      AppLockService.instance.unlock();
    } else if (_error == null) {
      setState(() => _error = 'Verifikasi biometrik gagal. Gunakan PIN.');
    }
  }

  Future<void> _showForgotPin() async {
    if (_checking) return;

    try {
      final user = await SessionService.currentUser();
      var email = (user?['email'] ?? '').toString().trim();

      if (!mounted) return;
      if (email.isEmpty) {
        final manual = await _askIdentifierForReset();
        if (manual == '__logout__') {
          await _confirmLogout();
          return;
        }
        email = manual?.trim() ?? '';
      }
      if (email.isEmpty || !email.contains('@')) {
        if (mounted) setState(() => _error = 'Email akun tidak ditemukan. Login ulang lalu coba lagi.');
        return;
      }

      setState(() => _checking = true);
      final sent = await AuthApi.forgotPin(email);
      if (!mounted) return;
      setState(() => _checking = false);

      final otpToken = (sent['otp_token'] ?? '').toString();
      if (otpToken.isEmpty) {
        if (mounted) setState(() => _error = 'Gagal memulai reset PIN. Coba lagi.');
        return;
      }

      final result = await _showOtpResetDialog(email: email, initialOtpToken: otpToken);
      if (!mounted || result == null) return;

      await _pinService.clearAll();
      await _pinService.setPin(result);
      await _pinService.setLockEnabled(true);
      await _pinService.setBiometricEnabled(false);
      await AppLockService.instance.refresh();
      AppLockService.instance.unlock();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('PIN baru berhasil dibuat. Silakan gunakan PIN baru.'),
          backgroundColor: _green,
        ),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Gagal memproses lupa PIN. Periksa koneksi lalu coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<String?> _showOtpResetDialog({required String email, required String initialOtpToken}) async {
    final otpC = TextEditingController();
    final pinC = TextEditingController();
    final confirmC = TextEditingController();
    String otpToken = initialOtpToken;
    String? error;
    bool submitting = false;
    int resendSeconds = 60;
    Timer? timer;


    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setD) {
          timer ??= (Timer.periodic(const Duration(seconds: 1), (t) {
            if (resendSeconds <= 1) { t.cancel(); setD(() => resendSeconds = 0); }
            else { setD(() => resendSeconds -= 1); }
          }));
          return AlertDialog(
            title: const Text('Reset PIN via OTP Email'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Kode OTP dikirim ke $email. Masukkan OTP dan PIN baru (6 digit).', style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 12),
                  TextField(controller: otpC, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'Kode OTP', border: OutlineInputBorder())),
                  const SizedBox(height: 8),
                  TextField(controller: pinC, keyboardType: TextInputType.number, obscureText: true, maxLength: 6, decoration: const InputDecoration(labelText: 'PIN Baru (6 digit)', border: OutlineInputBorder())),
                  const SizedBox(height: 8),
                  TextField(controller: confirmC, keyboardType: TextInputType.number, obscureText: true, maxLength: 6, decoration: const InputDecoration(labelText: 'Konfirmasi PIN Baru', border: OutlineInputBorder())),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ],
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: (resendSeconds > 0 || submitting) ? null : () async {
                      setD(() { submitting = true; error = null; });
                      try {
                        final sent = await AuthApi.forgotPin(email);
                        otpToken = (sent['otp_token'] ?? otpToken).toString();
                        resendSeconds = 60;
                        timer?.cancel();
                        timer = Timer.periodic(const Duration(seconds: 1), (t) {
                          if (resendSeconds <= 1) { t.cancel(); setD(() => resendSeconds = 0); }
                          else { setD(() => resendSeconds -= 1); }
                        });
                        setD(() { submitting = false; error = 'Kode OTP baru telah dikirim.'; });
                      } catch (e) {
                        setD(() { submitting = false; error = e.toString(); });
                      }
                    },
                    child: Text(resendSeconds > 0 ? 'Kirim ulang OTP (${resendSeconds}s)' : 'Kirim ulang OTP'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: submitting ? null : () => Navigator.pop(dialogContext), child: const Text('Batal')),
              ElevatedButton(
                onPressed: submitting ? null : () async {
                  final otp = otpC.text.trim();
                  final pin = pinC.text.trim();
                  final confirm = confirmC.text.trim();
                  if (otp.length != 6) { setD(() => error = 'Kode OTP harus 6 digit.'); return; }
                  if (!RegExp(r'^\d{6}$').hasMatch(pin)) { setD(() => error = 'PIN harus 6 digit angka.'); return; }
                  if (pin != confirm) { setD(() => error = 'Konfirmasi PIN tidak sama.'); return; }
                  setD(() { submitting = true; error = null; });
                  try {
                    await AuthApi.resetPin(otpToken: otpToken, otp: otp, pin: pin);
                    if (dialogContext.mounted) Navigator.pop(dialogContext, pin);
                  } on ApiException catch (e) {
                    setD(() { submitting = false; error = e.message; });
                  } catch (e) {
                    setD(() { submitting = false; error = 'Gagal reset PIN. Coba lagi.'; });
                  }
                },
                child: submitting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Simpan PIN Baru'),
              ),
            ],
          );
        },
      ),
    );
    timer?.cancel();
    otpC.dispose(); pinC.dispose(); confirmC.dispose();
    return result;
  }

  Future<String?> _askIdentifierForReset() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Lupa PIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Data akun tidak terbaca. Masukkan email/nomor HP akun Anda, atau keluar lalu login ulang.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email / Nomor HP',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, '__logout__'),
            child: const Text('Keluar & login ulang'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Lanjut'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar & Login Ulang'),
        content: const Text(
          'PIN dan biometrik akan dihapus. Anda perlu login kembali untuk '
          'membuat PIN baru.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _checking = true);
    try {
      await AuthApi.logout();
    } finally {
      AppLockService.instance.unlock();
      appNavigatorKey.currentState?.pushNamedAndRemoveUntil(
        '/login',
        (route) => false,
      );
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lockedOut = _isLockedOut;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: _darkGreen,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF166534), _darkGreen],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/images/arenasports_icon.png',
                        width: 118,
                        height: 56,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 18),
                      const Icon(
                        Icons.lock_rounded,
                        color: Color(0xFFA5EFBF),
                        size: 30,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Aplikasi Terkunci',
                        style: TextStyle(
                          color: context.appColors.surface,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _name.isEmpty
                            ? 'Masukkan PIN untuk melanjutkan'
                            : 'Halo $_name, masukkan PIN untuk melanjutkan',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 24),
                      _pinDots(),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 20,
                        child: Text(
                          lockedOut
                              ? 'Tunggu $_lockoutSecondsLeft detik lagi.'
                              : (_error ?? ''),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: lockedOut
                                ? const Color(0xFFFFD166)
                                : const Color(0xFFFFA8A8),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _keypad(enabled: !lockedOut && !_checking),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed:
                              (_checking ||
                                  lockedOut ||
                                  _pin.length < (_pinLength ?? 4))
                              ? null
                              : _submitPin,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _green,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: Colors.white24,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _checking
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: context.appColors.surface,
                                  ),
                                )
                              : const Text(
                                  'BUKA',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                        ),
                      ),
                      if (_biometricEnabled && _biometricAvailable) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _checking ? null : _unlockWithBiometrics,
                          icon: const Icon(Icons.fingerprint_rounded),
                          label: const Text('Buka dengan Biometrik'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFA5EFBF),
                            side: const BorderSide(color: Color(0xFF54E28C)),
                            minimumSize: const Size(double.infinity, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _checking ? null : _showForgotPin,
                        child: Text(
                          'Lupa PIN?',
                          style: TextStyle(
                            color: context.appColors.surface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pinDots() {
    final visibleLength = _pinLength ?? (_pin.length < 4 ? 4 : _pin.length);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(visibleLength, (index) {
        final filled = index < _pin.length;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 7),
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? const Color(0xFF54E28C) : Colors.transparent,
            border: Border.all(
              color: filled ? const Color(0xFF54E28C) : Colors.white38,
              width: 1.5,
            ),
          ),
        );
      }),
    );
  }

  Widget _keypad({required bool enabled}) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9'];
    return Column(
      children: [
        for (var row = 0; row < 3; row++)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var column = 0; column < 3; column++)
                _keyButton(keys[row * 3 + column], enabled: enabled),
            ],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 84, height: 66),
            _keyButton('0', enabled: enabled),
            SizedBox(
              width: 84,
              height: 66,
              child: Center(
                child: IconButton(
                  onPressed: enabled ? _onBackspace : null,
                  icon: Icon(
                    Icons.backspace_outlined,
                    color: context.appColors.surface,
                    size: 24,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _keyButton(String digit, {required bool enabled}) {
    return SizedBox(
      width: 84,
      height: 66,
      child: Center(
        child: InkWell(
          onTap: enabled ? () => _onDigit(digit) : null,
          borderRadius: BorderRadius.circular(40),
          child: Container(
            width: 60,
            height: 60,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: enabled ? 0.08 : 0.03),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Text(
              digit,
              style: TextStyle(
                color: enabled ? Colors.white : Colors.white38,
                fontSize: 24,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

