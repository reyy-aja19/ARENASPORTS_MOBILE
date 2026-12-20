import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/match_model.dart';
import '../theme/app_theme.dart';
import '../utils/currency_format.dart';

class OpenMatchJoinInput {
  final String? teamName;
  final int? memberCount;

  const OpenMatchJoinInput({
    this.teamName,
    this.memberCount,
  });
}

Future<OpenMatchJoinInput?> showOpenMatchJoinSheet(
  BuildContext context, {
  required MatchModel match,
}) {
  return showModalBottomSheet<OpenMatchJoinInput>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _OpenMatchJoinSheet(match: match),
  );
}

class _OpenMatchJoinSheet extends StatefulWidget {
  const _OpenMatchJoinSheet({required this.match});

  final MatchModel match;

  @override
  State<_OpenMatchJoinSheet> createState() => _OpenMatchJoinSheetState();
}

class _OpenMatchJoinSheetState extends State<_OpenMatchJoinSheet> {
  final _formKey = GlobalKey<FormState>();
  final _teamCtrl = TextEditingController();
  final _memberCtrl = TextEditingController(text: '1');

  @override
  void dispose() {
    _teamCtrl.dispose();
    _memberCtrl.dispose();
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
    if (widget.match.isGroupMatch) {
      if (!(_formKey.currentState?.validate() ?? false)) return;
      Navigator.pop(
        context,
        OpenMatchJoinInput(
          teamName: _teamCtrl.text.trim(),
          memberCount: _memberCount.clamp(1, 50),
        ),
      );
      return;
    }
    Navigator.pop(context, const OpenMatchJoinInput());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final match = widget.match;
    final isGroup = match.isGroupMatch;
    final remaining = (match.jumlahPemain - match.jumlahBergabung).clamp(0, match.jumlahPemain);
    final dateText = match.tanggal.length >= 10
        ? match.tanggal.substring(0, 10)
        : match.tanggal;
    final fee = match.biayaPerPemain ?? 0;
    final feeText = fee <= 0
        ? 'Gratis'
        : '${formatRupiah(fee)}/pemain';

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
                        Icons.groups_rounded,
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
                            isGroup ? 'Gabung Cari Lawan' : 'Gabung Open Match',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isGroup
                                ? 'Daftarkan nama tim/kelompok kamu untuk bertanding.'
                                : 'Konfirmasi keikutsertaan sebagai pemain individu.',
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
                              match.modeLabel.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            feeText,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: c.textSecondary,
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
                if (isGroup) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                        'Nama Tim / Kelompok',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      const Text(
                        ' *',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.error,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _teamCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      hintText: 'Contoh: Tim Futsal Bintang',
                      prefixIcon: Icon(Icons.groups_outlined),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Nama tim/kelompok wajib diisi';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Jumlah Anggota',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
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
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _submit,
                    icon: const Icon(Icons.group_add_outlined, size: 20),
                    label: Text(isGroup ? 'Gabung Tim' : 'Ya, Gabung Sekarang'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
