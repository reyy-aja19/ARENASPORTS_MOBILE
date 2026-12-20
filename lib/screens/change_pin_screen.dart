import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:flutter/services.dart';

import '../services/app_lock_service.dart';
import '../services/pin_service.dart';
import '../services/session_service.dart';
import 'forgot_pin_screen.dart';

class ChangePinScreen extends StatefulWidget {
  const ChangePinScreen({super.key});

  @override
  State<ChangePinScreen> createState() => _ChangePinScreenState();
}

class _ChangePinScreenState extends State<ChangePinScreen> {
  final _oldPinController = TextEditingController();
  final _newPinController = TextEditingController();
  final _confirmPinController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _hasPin = false;
  bool _loadError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      final hasPin = await PinService.instance.hasPin().timeout(
        const Duration(seconds: 8),
      );
      if (!mounted) return;
      setState(() {
        _hasPin = hasPin;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = true;
      });
      _show(
        'Gagal memuat status PIN. Coba buka ulang halaman ini.',
        Colors.red,
      );
    }
  }

  @override
  void dispose() {
    _oldPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<bool> _verifyOldPin(String pin) async {
    final result = await PinService.instance.verifyPin(pin);
    if (!mounted) return false;

    switch (result.status) {
      case PinVerifyStatus.success:
        return true;
      case PinVerifyStatus.lockedOut:
        _show(
          'Terlalu banyak percobaan. Tunggu ${result.retryAfter.inSeconds} detik.',
          Colors.red,
        );
        return false;
      case PinVerifyStatus.incorrect:
        _show(
          result.attemptsLeft > 0
              ? 'PIN lama tidak sesuai. Sisa ${result.attemptsLeft} percobaan.'
              : 'PIN lama tidak sesuai.',
          Colors.red,
        );
        return false;
      case PinVerifyStatus.notSet:
        _show('PIN belum dibuat.', Colors.orange);
        return false;
    }
  }

  Future<void> _save() async {
    final oldPin = _oldPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (_hasPin) {
      if (oldPin.length < 4) {
        _show('Masukkan PIN lama Anda.', Colors.orange);
        return;
      }
      final validOld = await _verifyOldPin(oldPin);
      if (!validOld) return;
    }

    if (newPin.length < 4 || newPin.length > 6) {
      _show('PIN baru harus 4-6 digit.', Colors.orange);
      return;
    }
    if (!RegExp(r'^\d+$').hasMatch(newPin)) {
      _show('PIN hanya boleh berisi angka.', Colors.orange);
      return;
    }
    if (newPin != confirmPin) {
      _show('Konfirmasi PIN tidak sama.', Colors.orange);
      return;
    }

    setState(() => _saving = true);
    try {
      await PinService.instance.setPin(newPin);
      await AppLockService.instance.refresh();
      if (!mounted) return;
      _show(_hasPin ? 'PIN berhasil diubah.' : 'PIN berhasil dibuat.', Colors.green);
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _show('Gagal menyimpan PIN: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removePin() async {
    final oldPin = _oldPinController.text.trim();
    if (oldPin.length < 4) {
      _show('Masukkan PIN lama untuk menghapus PIN.', Colors.orange);
      return;
    }
    if (!await _verifyOldPin(oldPin)) return;
    if (!mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus PIN?'),
        content: const Text(
          'Kunci aplikasi dan biometrik akan dinonaktifkan. Anda dapat '
          'membuat PIN baru kapan saja.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus PIN'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await PinService.instance.clearAll();
      await AppLockService.instance.refresh();
      if (!mounted) return;
      _show('PIN dan kunci aplikasi dihapus.', Colors.green);
      Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _show(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        title: Text(_hasPin ? 'Ubah PIN' : 'Buat PIN'),
        backgroundColor: context.appColors.surface,
        foregroundColor: context.appColors.textPrimary,
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, color: Colors.red, size: 40),
                        const SizedBox(height: 12),
                        const Text(
                          'Gagal memuat status PIN.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Periksa penyimpanan perangkat lalu coba lagi.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF6B7280)),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _load,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: context.appColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _hasPin
                          ? 'Masukkan PIN lama, lalu buat PIN baru. PIN hanya '
                                'disimpan sebagai hash terenkripsi di perangkat '
                                'Anda.'
                          : 'Buat PIN 4-6 digit untuk mengunci aplikasi saat '
                                'dibuka kembali.',
                      style: const TextStyle(color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 20),
                    if (_hasPin) ...[
                      _pinField(
                        controller: _oldPinController,
                        label: 'PIN Lama',
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _saving
                              ? null
                              : () async {
                                  final user = await SessionService.currentUser();
                                  final email = (user?['email'] ?? '').toString().trim();
                                  if (!context.mounted) return;
                                  final ok = await ForgotPinScreen.open(context, initialEmail: email);
                                  if (ok && context.mounted) {
                                    Navigator.pop(context, true);
                                  }
                                },
                          child: const Text('Lupa PIN?'),
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    _pinField(
                      controller: _newPinController,
                      label: 'PIN Baru',
                    ),
                    const SizedBox(height: 14),
                    _pinField(
                      controller: _confirmPinController,
                      label: 'Konfirmasi PIN Baru',
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _saving ? null : _save,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(_saving ? 'Menyimpan...' : 'Simpan PIN'),
                      ),
                    ),
                    if (_hasPin) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton(
                          onPressed: _saving ? null : _removePin,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red.shade600,
                            side: BorderSide(color: Colors.red.shade200),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Hapus PIN & Nonaktifkan Kunci'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _pinField({
    required TextEditingController controller,
    required String label,
  }) {
    return TextField(
      controller: controller,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: 6,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        filled: true,
        fillColor: context.appColors.surfaceMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

