import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/match_model.dart';
import '../services/session_service.dart';
import '../theme/app_theme.dart';
import '../utils/currency_format.dart';

class EventRegistrationInput {
  final String teamName;
  final String captainName;
  final String captainPhone;
  final int memberCount;
  final String notes;

  const EventRegistrationInput({
    required this.teamName,
    required this.captainName,
    required this.captainPhone,
    required this.memberCount,
    required this.notes,
  });
}

Future<EventRegistrationInput?> showEventRegisterSheet(
  BuildContext context, {
  required MatchModel match,
}) async {
  final currentUser = await SessionService.currentUser();
  if (!context.mounted) return null;

  return showModalBottomSheet<EventRegistrationInput>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _EventRegisterSheet(
      match: match,
      initialCaptainName: currentUser?['name']?.toString() ?? '',
      initialPhone: currentUser?['phone']?.toString() ?? '',
    ),
  );
}

class _EventRegisterSheet extends StatefulWidget {
  const _EventRegisterSheet({
    required this.match,
    required this.initialCaptainName,
    required this.initialPhone,
  });

  final MatchModel match;
  final String initialCaptainName;
  final String initialPhone;

  @override
  State<_EventRegisterSheet> createState() => _EventRegisterSheetState();
}

class _EventRegisterSheetState extends State<_EventRegisterSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _teamCtrl;
  late final TextEditingController _captainCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _memberCtrl;
  late final TextEditingController _notesCtrl;
  bool _agree = false;
  bool _showAgreeError = false;

  @override
  void initState() {
    super.initState();
    _teamCtrl = TextEditingController();
    _captainCtrl = TextEditingController(text: widget.initialCaptainName);
    _phoneCtrl = TextEditingController(text: widget.initialPhone);
    _memberCtrl = TextEditingController(text: '5');
    _notesCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _teamCtrl.dispose();
    _captainCtrl.dispose();
    _phoneCtrl.dispose();
    _memberCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  int get _memberCount => int.tryParse(_memberCtrl.text.trim()) ?? 1;

  void _stepMember(int delta) {
    final next = (_memberCount + delta).clamp(1, 50);
    setState(() {
      _memberCtrl.text = next.toString();
    });
  }

  void _submit() {
    final valid = _formKey.currentState?.validate() ?? false;
    if (!_agree) {
      setState(() => _showAgreeError = true);
    }
    if (!valid || !_agree) return;

    Navigator.pop(
      context,
      EventRegistrationInput(
        teamName: _teamCtrl.text.trim(),
        captainName: _captainCtrl.text.trim(),
        captainPhone: _phoneCtrl.text.trim(),
        memberCount: _memberCount.clamp(1, 50),
        notes: _notesCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final match = widget.match;
    final remaining = (match.jumlahPemain - match.jumlahBergabung).clamp(0, match.jumlahPemain);
    final dateText = match.tanggal.length >= 10
        ? match.tanggal.substring(0, 10)
        : match.tanggal;
    final feeText = match.registrationFee <= 0
        ? 'GRATIS'
        : formatRupiah(match.registrationFee);

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: c.border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.lightGreen,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.emoji_events_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            match.isTournament
                                ? 'Pendaftaran Turnamen'
                                : 'Pendaftaran Event',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Lengkapi data tim untuk konfirmasi ke penyelenggara',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close_rounded, color: c.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Event Summary Card (matching web modal summary)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.surfaceMuted,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: c.lightGreen,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              match.isTournament ? 'TURNAMEN' : 'EVENT',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: match.registrationFee <= 0
                                  ? c.lightGreen
                                  : (context.isDark
                                      ? const Color(0xFF2B2110)
                                      : const Color(0xFFFFFBEB)),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              feeText,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: match.registrationFee <= 0
                                    ? AppColors.primary
                                    : (context.isDark
                                        ? const Color(0xFFFBBF24)
                                        : const Color(0xFFB45309)),
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Sisa $remaining slot',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: remaining > 0
                                  ? AppColors.primary
                                  : AppColors.error,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        match.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${match.fieldName.isEmpty ? 'Venue ArenaSports' : match.fieldName} • $dateText • ${match.startTime} - ${match.endTime}',
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                _fieldLabel('Nama Tim / Peserta', requiredField: true),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _teamCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    hintText: 'Contoh: Garuda FC / Tim Badminton A',
                    prefixIcon: Icon(Icons.groups_outlined),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Nama tim wajib diisi';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                _fieldLabel('Nama Ketua / Kapten Tim', requiredField: true),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _captainCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    hintText: 'Masukkan nama penanggung jawab tim',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Nama ketua tim wajib diisi';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                _fieldLabel('No. WhatsApp Aktif', requiredField: true),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s-]')),
                  ],
                  decoration: const InputDecoration(
                    hintText: 'Contoh: 081234567890',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: (v) {
                    final digits = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                    if (digits.isEmpty) {
                      return 'Nomor WhatsApp wajib diisi';
                    }
                    if (digits.length < 9) {
                      return 'Nomor WhatsApp minimal 9 digit';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                _fieldLabel('Jumlah Anggota Tim', requiredField: true),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _stepButton(
                      icon: Icons.remove_rounded,
                      onTap: () => _stepMember(-1),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _memberCtrl,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          suffixText: 'orang',
                        ),
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim()) ?? 0;
                          if (n < 1) return 'Minimal 1 orang';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    _stepButton(
                      icon: Icons.add_rounded,
                      onTap: () => _stepMember(1),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                _fieldLabel('Catatan Tambahan (Opsional)'),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Contoh: warna jersey, jadwal preferensi, dll.',
                  ),
                ),
                const SizedBox(height: 12),

                Container(
                  decoration: BoxDecoration(
                    color: _showAgreeError && !_agree
                        ? (context.isDark
                            ? const Color(0xFF33181B)
                            : const Color(0xFFFEF2F2))
                        : c.surfaceMuted,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _showAgreeError && !_agree
                          ? AppColors.error
                          : c.border,
                    ),
                  ),
                  child: CheckboxListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: AppColors.primary,
                    value: _agree,
                    onChanged: (v) => setState(() {
                      _agree = v ?? false;
                      if (_agree) _showAgreeError = false;
                    }),
                    title: Text(
                      'Saya setuju data tim dikirim ke penyelenggara (${match.organizer}) dan melanjutkan konfirmasi via WhatsApp.',
                      style: TextStyle(
                        fontSize: 12,
                        color: c.textPrimary,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
                if (_showAgreeError && !_agree) ...[
                  const SizedBox(height: 4),
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Text(
                      'Centang persetujuan terlebih dahulu.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _submit,
                    icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
                    label: const Text('Daftar & Konfirmasi WhatsApp'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text, {bool requiredField = false}) {
    return Row(
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: context.appColors.textPrimary,
          ),
        ),
        if (requiredField)
          const Text(
            ' *',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.error,
            ),
          ),
      ],
    );
  }

  Widget _stepButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final c = context.appColors;
    return Material(
      color: c.surfaceMuted,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border),
          ),
          child: Icon(icon, color: AppColors.primary),
        ),
      ),
    );
  }
}
