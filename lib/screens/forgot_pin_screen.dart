import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/api_client.dart';
import '../services/app_lock_service.dart';
import '../services/auth_api.dart';
import '../services/pin_service.dart';
import '../services/session_service.dart';
import '../app_navigator.dart';

class ForgotPinScreen extends StatefulWidget {
  const ForgotPinScreen({super.key, this.initialEmail = '', this.onClose});

  final String initialEmail;
  final void Function(bool ok)? onClose;

  static Future<bool> open(BuildContext context, {String initialEmail = ''}) async {
    final nav = appNavigatorKey.currentState ?? Navigator.maybeOf(context);
    if (nav == null) return false;
    final result = await nav.push<bool>(
      MaterialPageRoute(
        builder: (_) => ForgotPinScreen(initialEmail: initialEmail),
      ),
    );
    return result == true;
  }

  @override
  State<ForgotPinScreen> createState() => _ForgotPinScreenState();
}

class _ForgotPinScreenState extends State<ForgotPinScreen> {
  final _emailC = TextEditingController();
  final _otpC = TextEditingController();
  final _pinC = TextEditingController();
  final _confirmC = TextEditingController();

  int _step = 1; // 1=email, 2=otp+pin
  bool _sending = false;
  bool _saving = false;
  String? _error;
  String _otpToken = '';
  int _resendSeconds = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _emailC.text = widget.initialEmail;
    _prefillEmail();
  }

  Future<void> _prefillEmail() async {
    if (_emailC.text.trim().isNotEmpty) return;
    try {
      final user = await SessionService.currentUser();
      final email = (user?['email'] ?? '').toString().trim();
      if (mounted && email.isNotEmpty && _emailC.text.trim().isEmpty) {
        _emailC.text = email;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailC.dispose();
    _otpC.dispose();
    _pinC.dispose();
    _confirmC.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _resendSeconds = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        t.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  Future<void> _sendOtp() async {
    final email = _emailC.text.trim();
    final emailOk = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
    if (!emailOk) {
      setState(() => _error = 'Masukkan email yang valid.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final sent = await AuthApi.forgotPin(email).timeout(const Duration(seconds: 30));
      final token = (sent['otp_token'] ?? sent['data']?['otp_token'] ?? '').toString();
      if (token.isEmpty) {
        setState(() {
          _sending = false;
          _error = 'Kode OTP gagal diproses. Coba lagi.';
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _sending = false;
        _otpToken = token;
        _step = 2;
        _error = null;
      });
      _startCountdown();
      _showSnack('Kode OTP telah dikirim ke email Anda.', Colors.green);
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Permintaan timeout. Coba lagi (proses kirim email mungkin butuh waktu).';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Gagal mengirim OTP. Coba lagi.';
      });
    }
  }

  Future<void> _resendOtp() async {
    if (_resendSeconds > 0 || _sending) return;
    await _sendOtpForResend();
  }

  Future<void> _sendOtpForResend() async {
    final email = _emailC.text.trim();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final sent = await AuthApi.forgotPin(email).timeout(const Duration(seconds: 30));
      final token = (sent['otp_token'] ?? sent['data']?['otp_token'] ?? _otpToken).toString();
      if (!mounted) return;
      setState(() {
        _sending = false;
        _otpToken = token;
      });
      _startCountdown();
      _showSnack('Kode OTP baru telah dikirim.', Colors.green);
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Permintaan timeout saat kirim ulang OTP. Coba lagi.';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Gagal kirim ulang OTP. Coba lagi.';
      });
    }
  }

  Future<void> _saveNewPin() async {
    final otp = _otpC.text.trim();
    final pin = _pinC.text.trim();
    final confirm = _confirmC.text.trim();
    if (otp.length != 6) {
      setState(() => _error = 'Kode OTP harus 6 digit.');
      return;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _error = 'PIN baru harus 6 digit angka.');
      return;
    }
    if (pin != confirm) {
      setState(() => _error = 'Konfirmasi PIN tidak sama.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AuthApi.resetPin(otpToken: _otpToken, otp: otp, pin: pin).timeout(const Duration(seconds: 30));

      // PENTING: sinkronkan PIN baru ke penyimpanan lokal (mekanisme sama dengan ubah PIN).
      await PinService.instance.clearAll();
      await PinService.instance.setPin(pin);
      await PinService.instance.setLockEnabled(true);
      await PinService.instance.setBiometricEnabled(false);
      await AppLockService.instance.refresh();
      AppLockService.instance.unlock();

      if (!mounted) return;
      _showSnack('PIN baru berhasil disimpan.', Colors.green);
      if (widget.onClose != null) {
        widget.onClose!(true);
      } else {
        Navigator.of(context).pop(true);
      }
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Permintaan timeout. Coba lagi.';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Gagal menyimpan PIN baru. Coba lagi.';
      });
    }
  }

  void _showSnack(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return PopScope(
      canPop: widget.onClose == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && widget.onClose != null) widget.onClose!(false);
      },
      child: Scaffold(
      appBar: AppBar(
        title: const Text('Lupa PIN'),
        leading: widget.onClose != null
            ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => widget.onClose!(false))
            : null,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _step == 1 ? 'Reset PIN (Step 1 dari 2)' : 'Verifikasi OTP (Step 2 dari 2)',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                _step == 1
                    ? 'Masukkan email akun Anda untuk menerima kode OTP reset PIN.'
                    : 'Masukkan kode OTP yang dikirim ke email Anda, lalu buat PIN baru.',
                style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              if (_step == 1) ...[
                TextField(
                  controller: _emailC,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _sending ? null : _sendOtp,
                    child: _sending
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Konfirmasi & Kirim OTP'),
                  ),
                ),
              ] else ...[
                TextField(
                  controller: _otpC,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    labelText: 'Kode OTP (6 digit)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.password_outlined),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _pinC,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    labelText: 'PIN Baru (6 digit)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _confirmC,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    labelText: 'Konfirmasi PIN Baru',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_reset_outlined),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton(
                      onPressed: (_resendSeconds > 0 || _sending || _saving) ? null : _resendOtp,
                      child: Text(_resendSeconds > 0 ? 'Kirim Ulang OTP ($_resendSeconds dtk)' : 'Kirim Ulang OTP'),
                    ),
                    if (_sending) const Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _saveNewPin,
                    child: _saving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Simpan PIN Baru'),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(_error!, style: TextStyle(color: cs.onErrorContainer, fontSize: 13)),
                ),
              ],
              const SizedBox(height: 16),
              if (_step == 2)
                TextButton.icon(
                  onPressed: _saving ? null : () => setState(() { _step = 1; _error = null; }),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Ubah Email'),
                ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}
