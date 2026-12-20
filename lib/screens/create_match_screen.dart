import 'dart:io';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../models/booking_model.dart';
import '../models/match_model.dart';
import '../services/api_client.dart';
import '../services/match_api.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_network_image.dart';
import '../widgets/skeleton_loading.dart';

class CreateMatchScreen extends StatefulWidget {
  final BookingModel? booking;
  final MatchModel? match;

  const CreateMatchScreen({super.key, this.booking, this.match});

  @override
  State<CreateMatchScreen> createState() => _CreateMatchScreenState();
}

class _CreateMatchScreenState extends State<CreateMatchScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _jmlPemainController = TextEditingController(text: '10');
  final _biayaController = TextEditingController();
  final _contactController = TextEditingController();
  final _descController = TextEditingController();
  final _hostTeamNameController = TextEditingController();
  final _hostMemberCountController = TextEditingController(text: '1');

  BookingModel? _selectedBooking;
  List<BookingModel> _eligibleBookings = const [];
  bool _isLoadingBookings = false;
  bool _isSubmitting = false;
  String? _loadError;
  String _biayaMode = 'Gratis';
  String _level = 'Santai';
  String _registrationType = 'Individu';
  String _coverImageSource = 'default'; // default | upload | keep
  XFile? _pickedCoverImage;
  final ImagePicker _imagePicker = ImagePicker();
  static const int _maxCoverBytes = 3 * 1024 * 1024; // 3MB (Open Match)

  final NumberFormat _idr = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  bool get _isEdit => widget.match != null;

  @override
  void initState() {
    super.initState();
    final match = widget.match;
    if (match != null) {
      _titleController.text = match.title;
      _jmlPemainController.text = match.jumlahPemain > 0
          ? match.jumlahPemain.toString()
          : '10';
      _descController.text = match.deskripsi;
      _contactController.text = match.contactPhone;
      _level = match.level.isNotEmpty ? match.level : 'Santai';
      _registrationType = match.registrationType.isNotEmpty
          ? match.registrationType
          : 'Individu';
      _biayaMode = (match.isFree || (match.biayaPerPemain ?? 0) <= 0)
          ? 'Gratis'
          : 'Patungan';
      if (_biayaMode == 'Patungan' && (match.biayaPerPemain ?? 0) > 0) {
        _biayaController.text = match.biayaPerPemain.toString();
      }
      _coverImageSource = (match.coverImageUrl ?? '').trim().isNotEmpty
          ? 'keep'
          : 'default';
    }
    _selectedBooking = widget.booking;
    if (_selectedBooking != null && _selectedBooking!.isPast) {
      _selectedBooking = null;
    }
    _jmlPemainController.addListener(_syncSuggestedCost);
    if (!_isEdit && _selectedBooking == null) {
      _loadEligibleBookings();
    } else {
      _syncSuggestedCost();
    }
  }

  @override
  void dispose() {
    _jmlPemainController.removeListener(_syncSuggestedCost);
    _titleController.dispose();
    _jmlPemainController.dispose();
    _biayaController.dispose();
    _contactController.dispose();
    _descController.dispose();
    _hostTeamNameController.dispose();
    _hostMemberCountController.dispose();
    super.dispose();
  }

  Future<void> _loadEligibleBookings() async {
    setState(() {
      _isLoadingBookings = true;
      _loadError = null;
    });
    try {
      final bookings = await MatchApi.fetchEligibleBookings();
      final filtered = bookings.where((b) => !b.isPast).toList();
      if (!mounted) return;
      setState(() {
        _eligibleBookings = filtered;
        _selectedBooking = filtered.isNotEmpty ? filtered.first : null;
        _isLoadingBookings = false;
      });
      _syncSuggestedCost();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingBookings = false;
        _loadError = e.message;
      });
    }
  }

  int get _suggestedCost {
    final booking = _selectedBooking;
    final players = int.tryParse(_jmlPemainController.text.trim()) ?? 0;
    if (booking == null || players <= 0) return 0;
    final total = booking.totalPrice;
    if (total <= 0) return 0;
    return (total / players).ceil();
  }

  void _syncSuggestedCost() {
    if (_biayaMode != 'Patungan') return;
    final suggestion = _suggestedCost;
    if (suggestion > 0 && _biayaController.text.trim().isEmpty) {
      _biayaController.text = suggestion.toString();
    }
    if (mounted) setState(() {});
  }

  String _formatDateId(String raw) {
    final s = raw.trim();
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (m == null) return s.isEmpty ? '-' : s;
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    if (y == null || mo == null || d == null || mo < 1 || mo > 12) return s;
    const months = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    return '$d ${months[mo - 1]} $y';
  }

  String _formatTimeHm(String raw) {
    final s = raw.trim();
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s);
    if (m == null) return s;
    return '${m.group(1)!.padLeft(2, '0')}.${m.group(2)}';
  }

  String _formatTimeRange(String start, String end) {
    final a = _formatTimeHm(start);
    final b = _formatTimeHm(end);
    if (a.isEmpty && b.isEmpty) return '-';
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    return '$a \u2013 $b';
  }

  InputDecoration _inputDecoration(
    String label,
    IconData icon, {
    bool enabled = true,
    String? hint,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: Icon(icon, color: enabled ? Colors.green : Colors.grey),
    fillColor: enabled ? Colors.white : context.appColors.surfaceMuted,
    filled: true,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Colors.green, width: 2),
    ),
  );

  Future<void> _pickCoverImage() async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked == null) return;
      final name = picked.name.toLowerCase();
      final validExt =
          name.endsWith('.jpg') ||
          name.endsWith('.jpeg') ||
          name.endsWith('.png') ||
          name.endsWith('.webp');
      if (!validExt) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Format gambar harus JPG, JPEG, PNG, atau WebP.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      final bytes = await picked.length();
      if (bytes > _maxCoverBytes) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ukuran gambar maksimal 3MB.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _pickedCoverImage = picked;
        _coverImageSource = 'upload';
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memilih gambar: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _submitData() async {
    if (_isSubmitting) return;
    if (!_formKey.currentState!.validate()) return;
    final booking = _selectedBooking;
    if (!_isEdit && booking == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih booking yang akan dijadikan Open Match.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (!_isEdit && booking != null && booking.isPast) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Booking yang sudah lewat tidak bisa dijadikan Open Match.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (_coverImageSource == 'upload' &&
        _pickedCoverImage == null &&
        !_isEdit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih foto untuk diupload.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (_coverImageSource == 'upload' &&
        _pickedCoverImage == null &&
        _isEdit &&
        (widget.match?.coverImageUrl ?? '').isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih foto untuk diupload.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final biaya = _biayaMode == 'Patungan'
        ? int.tryParse(_biayaController.text.trim())
        : null;
    if (_biayaMode == 'Patungan' && (biaya == null || biaya <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Masukkan biaya patungan per pemain.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final isGroup = _registrationType == 'Kelompok';
    if (isGroup && _hostTeamNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nama kelompok/tim host wajib diisi.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final hostMemberCount = int.tryParse(
      _hostMemberCountController.text.trim(),
    );
    if (isGroup && (hostMemberCount == null || hostMemberCount < 1)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Jumlah anggota kelompok host tidak valid.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    showAppLoadingDialog(
      context,
      message: _isEdit ? 'Menyimpan perubahan...' : 'Membuat open match...',
    );

    try {
      if (_isEdit) {
        await MatchApi.updateMatch(
          matchId: widget.match!.id,
          title: _titleController.text.trim(),
          jumlahPemain: int.parse(_jmlPemainController.text.trim()),
          deskripsi: _descController.text.trim(),
          biayaMode: _biayaMode,
          biayaPerPemain: biaya,
          level: _level,
          contactPhone: _contactController.text.trim(),
          registrationType: _registrationType,
          hostTeamName: isGroup ? _hostTeamNameController.text.trim() : null,
          hostMemberCount: isGroup ? hostMemberCount : null,
          coverImageSource:
              _coverImageSource == 'upload' && _pickedCoverImage == null
              ? 'keep'
              : _coverImageSource,
          coverImagePath: _pickedCoverImage?.path,
        );
      } else {
        await MatchApi.createMatch(
          bookingId: booking!.id,
          title: _titleController.text.trim(),
          jumlahPemain: int.parse(_jmlPemainController.text.trim()),
          deskripsi: _descController.text.trim(),
          biayaMode: _biayaMode,
          biayaPerPemain: biaya,
          level: _level,
          contactPhone: _contactController.text.trim(),
          registrationType: _registrationType,
          hostTeamName: isGroup ? _hostTeamNameController.text.trim() : null,
          hostMemberCount: isGroup ? hostMemberCount : null,
          coverImageSource: _coverImageSource == 'keep'
              ? 'default'
              : _coverImageSource,
          coverImagePath: _pickedCoverImage?.path,
        );
      }

      if (!mounted) return;
      Navigator.pop(context); // loading
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEdit
                ? 'Open Match berhasil diperbarui.'
                : 'Match Berhasil Dibuat!',
          ),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal membuat match: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _selectCard({
    required bool selected,
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: Duration(milliseconds: 150),
        padding: EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? context.appColors.lightGreen : context.appColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : Color(0xFFDCE5DF),
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected
                      ? AppColors.primary
                      : context.appColors.textSecondary,
                ),
                Spacer(),
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 18,
                  color: selected
                      ? AppColors.primary
                      : Color(0xFF8A9690),
                ),
              ],
            ),
            SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: selected
                    ? Color(0xFF14532D)
                    : context.appColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverImageSection() {
    final existingUrl = widget.match?.coverImageUrl ?? widget.match?.imageUrl;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFDCEBE2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_isEdit)
                ChoiceChip(
                  label: const Text('Pertahankan foto'),
                  selected: _coverImageSource == 'keep',
                  onSelected: (_) => setState(() => _coverImageSource = 'keep'),
                  selectedColor: AppColors.primary,
                  labelStyle: TextStyle(
                    color: _coverImageSource == 'keep'
                        ? Colors.white
                        : const Color(0xFF334155),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ChoiceChip(
                label: const Text('Foto default lapangan'),
                selected: _coverImageSource == 'default',
                onSelected: (_) =>
                    setState(() => _coverImageSource = 'default'),
                selectedColor: AppColors.primary,
                labelStyle: TextStyle(
                  color: _coverImageSource == 'default'
                      ? Colors.white
                      : const Color(0xFF334155),
                  fontWeight: FontWeight.w600,
                ),
              ),
              ChoiceChip(
                label: const Text('Upload foto sendiri'),
                selected: _coverImageSource == 'upload',
                onSelected: (_) => setState(() => _coverImageSource = 'upload'),
                selectedColor: AppColors.primary,
                labelStyle: TextStyle(
                  color: _coverImageSource == 'upload'
                      ? Colors.white
                      : Color(0xFF334155),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: _coverImageSource == 'upload' && _pickedCoverImage != null
                  ? Image.file(File(_pickedCoverImage!.path), fit: BoxFit.cover)
                  : (_coverImageSource == 'keep' &&
                        (existingUrl ?? '').isNotEmpty)
                  ? AppNetworkImage(
                      existingUrl,
                      fit: BoxFit.cover,
                      fallbackIcon: Icons.image_outlined,
                    )
                  : Container(
                      color: context.appColors.lightGreen,
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.image_outlined,
                              color: AppColors.primary,
                              size: 34,
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Menggunakan foto default lapangan/venue',
                              style: TextStyle(
                                color: Color(0xFF2F6B4F),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          if (_coverImageSource == 'upload') ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickCoverImage,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      _pickedCoverImage == null
                          ? 'Pilih Gambar'
                          : 'Ganti Gambar',
                    ),
                  ),
                ),
                if (_pickedCoverImage != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: () => setState(() => _pickedCoverImage = null),
                    icon: const Icon(Icons.close, color: Colors.redAccent),
                    tooltip: 'Hapus pilihan',
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _pickedCoverImage?.name ?? 'Belum ada file dipilih.',
              style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              'Format: JPG/JPEG/PNG/WebP. Maks 3MB.',
              style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
            ),
          ] else if (_coverImageSource == 'default')
            Text(
              'Sistem akan memakai foto default dari lapangan/venue booking.',
              style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
            )
          else
            Text(
              'Foto saat ini akan dipertahankan.',
              style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
            ),
        ],
      ),
    );
  }

  Widget _buildBookingPicker() {
    return FormField<BookingModel>(
      initialValue: _selectedBooking,
      validator: (_) =>
          _selectedBooking == null ? 'Pilih booking terlebih dahulu' : null,
      builder: (field) {
        final selected = _selectedBooking;
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openBookingPicker(field),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: 'Pilih Booking',
              labelStyle: const TextStyle(color: Color(0xFF4D6658)),
              filled: true,
              fillColor: context.appColors.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: 2, right: 6),
                child: Icon(
                  Icons.event_available_rounded,
                  color: Color(0xFF168653),
                ),
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 44,
                minHeight: 44,
              ),
              suffixIcon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Color(0xFF6B7F74),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: field.hasError ? Colors.red : const Color(0xFFD7E8DC),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Color(0xFF168653),
                  width: 1.6,
                ),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Colors.red),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: Colors.red, width: 1.6),
              ),
              errorText: field.errorText,
            ),
            child: selected == null
                ? Padding(
                    padding: EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      'Pilih booking untuk dijadikan Open Match',
                      style: TextStyle(fontSize: 13, color: Color(0xFF6B7F74)),
                    ),
                  )
                : _bookingPickerContent(selected),
          ),
        );
      },
    );
  }

  Future<void> _openBookingPicker(FormFieldState<BookingModel> field) async {
    final picked = await showModalBottomSheet<BookingModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0E7E2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  'Pilih Booking',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1F3A2E),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Pilih booking aktif yang akan dijadikan Open Match.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF6B7F74)),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _eligibleBookings.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final item = _eligibleBookings[index];
                      final isSelected = _selectedBooking?.id == item.id;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(sheetContext, item),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? context.appColors.lightGreen
                                : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF168653)
                                  : const Color(0xFFE3EEE7),
                              width: isSelected ? 1.6 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: _bookingPickerContent(item)),
                              if (isSelected)
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF168653),
                                  size: 20,
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (picked == null) return;
    setState(() {
      _selectedBooking = picked;
      _biayaController.clear();
    });
    field.didChange(picked);
    _syncSuggestedCost();
  }

  Widget _bookingPickerContent(BookingModel item) {
    final court = item.courtName.isNotEmpty ? item.courtName : 'Lapangan';
    final date = _formatDateId(item.bookingDate);
    final time = _formatTimeRange(item.startTime, item.endTime);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          court,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1F3A2E),
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            const Icon(
              Icons.calendar_month_rounded,
              size: 13,
              color: Color(0xFF6B7F74),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                date,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFF4D6658)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            const Icon(
              Icons.access_time_rounded,
              size: 13,
              color: Color(0xFF6B7F74),
            ),
            const SizedBox(width: 4),
            Text(
              time,
              style: const TextStyle(fontSize: 12, color: Color(0xFF4D6658)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _bookingPreview(BookingModel booking) {
    final venue = booking.venueName.isNotEmpty
        ? booking.venueName
        : 'Venue ArenaSports';
    final court = booking.courtName.isNotEmpty ? booking.courtName : '-';
    final sport = (booking.court?.type ?? '').trim().isNotEmpty
        ? booking.court!.type.trim()
        : '-';
    final address = booking.venueAddress.trim().isNotEmpty
        ? booking.venueAddress.trim()
        : 'Alamat venue belum tersedia';
    final date = _formatDateId(booking.bookingDate);
    final time = _formatTimeRange(booking.startTime, booking.endTime);
    final total = _idr.format(booking.totalPrice);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD7E8DC)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: context.appColors.lightGreen,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE3F3E9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.event_available_rounded,
                    color: Color(0xFF168653),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Detail Booking',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: Color(0xFF14532D),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.appColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFD7E8DC)),
                  ),
                  child: const Text(
                    'Terpilih',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF168653),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(
              children: [
                _previewRow(
                  Icons.storefront_rounded,
                  'Nama Venue',
                  venue,
                  emphasize: true,
                ),
                _previewRow(
                  Icons.sports_soccer_rounded,
                  'Lapangan',
                  court,
                  emphasize: true,
                ),
                _previewRow(Icons.sports_rounded, 'Jenis Olahraga', sport),
                _previewRow(Icons.location_on_outlined, 'Lokasi', address),
                _previewRow(Icons.calendar_month_rounded, 'Tanggal', date),
                _previewRow(Icons.access_time_rounded, 'Jam Bermain', time),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: context.appColors.surfaceMuted,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
              border: Border(top: BorderSide(color: context.appColors.border)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.payments_outlined,
                  size: 18,
                  color: Color(0xFF168653),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Total Booking',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF4D6658),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  total,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF14532D),
                  ),
                ),
              ],
            ),
          ),
          if (_biayaMode == 'Patungan' && _suggestedCost > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.groups_outlined,
                    size: 16,
                    color: Color(0xFF168653),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Saran patungan: ${_idr.format(_suggestedCost)} / pemain',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF4D6658),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _previewRow(
    IconData icon,
    String label,
    String value, {
    bool emphasize = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: context.appColors.lightGreen,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: const Color(0xFF168653)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF6B7F74),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF1F3A2E),
                    fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final booking = _selectedBooking;

    return Scaffold(
      backgroundColor: context.appColors.surface,
      appBar: AppBar(
        title: Text(
          _isEdit ? 'Edit Open Match' : 'Buat Match Baru',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        elevation: 0,
        backgroundColor: context.appColors.surface,
        foregroundColor: context.appColors.textPrimary,
      ),
      body: (_isLoadingBookings && widget.booking == null && !_isEdit)
          ? const SkeletonListPage(
              itemCount: 4,
              itemHeight: 96,
              hasHeader: true,
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Detail Open Match',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (!_isEdit && widget.booking == null) ...[
                      if (_loadError != null)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _loadError!,
                              style: const TextStyle(color: Colors.red),
                            ),
                            TextButton.icon(
                              onPressed: _loadEligibleBookings,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Coba Lagi'),
                            ),
                          ],
                        )
                      else if (_eligibleBookings.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: context.isDark
                                ? const Color(0xFF2B2110)
                                : const Color(0xFFFFF8E1),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: context.isDark
                                  ? const Color(0xFF5C4218)
                                  : const Color(0xFFF2DFB3),
                            ),
                          ),
                          child: Text(
                            'Tidak ada booking aktif yang bisa dijadikan Open Match. Pastikan booking sudah DP/Lunas dan belum dimulai.',
                            style: TextStyle(
                              color: context.isDark
                                  ? const Color(0xFFFDE68A)
                                  : const Color(0xFF805A12),
                            ),
                          ),
                        )
                      else
                        _buildBookingPicker(),
                      const SizedBox(height: 15),
                    ],

                    if (booking != null) _bookingPreview(booking),
                    if (_isEdit && booking == null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.appColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFDCEBE2)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${widget.match?.venueName ?? '-'}\n${widget.match?.fieldName ?? '-'}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1F3A2E),
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_formatDateId(widget.match?.tanggal ?? '-')}\n${_formatTimeRange(widget.match?.startTime ?? '', widget.match?.endTime ?? '')}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF4D6658),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),

                    const Text(
                      'Foto Card Open Match',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    _buildCoverImageSection(),
                    const SizedBox(height: 16),

                    const Text(
                      'Jenis Pendaftaran',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _selectCard(
                            selected: _registrationType == 'Individu',
                            title: 'Individu',
                            subtitle: 'Cari pemain',
                            icon: Icons.person_outline,
                            onTap: () => setState(() {
                              _registrationType = 'Individu';
                              if (!_isEdit) {
                                _jmlPemainController.text = '10';
                                _hostMemberCountController.text = '1';
                              }
                            }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _selectCard(
                            selected: _registrationType == 'Kelompok',
                            title: 'Kelompok',
                            subtitle: 'Cari lawan tim',
                            icon: Icons.groups_outlined,
                            onTap: () => setState(() {
                              _registrationType = 'Kelompok';
                              if (!_isEdit) {
                                _hostMemberCountController.text = '5';
                                _jmlPemainController.text = '2';
                              }
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _registrationType == 'Kelompok'
                          ? '1 kelompok = 1 slot. Cocok untuk mencari lawan tim.'
                          : '1 orang = 1 slot. Cocok untuk mencari pemain tambahan.',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.appColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (_registrationType == 'Kelompok') ...[
                      TextFormField(
                        controller: _hostTeamNameController,
                        decoration: _inputDecoration(
                          'Nama Tim/ Kelompok Host',
                          Icons.flag_outlined,
                        ),
                        validator: (v) =>
                            _registrationType == 'Kelompok' &&
                                (v == null || v.trim().isEmpty)
                            ? 'Nama kelompok host wajib diisi'
                            : null,
                      ),
                      const SizedBox(height: 15),
                      TextFormField(
                        controller: _hostMemberCountController,
                        keyboardType: TextInputType.number,
                        decoration: _inputDecoration(
                          'Jumlah Anggota Tim Host',
                          Icons.groups_2_outlined,
                        ),
                        validator: (v) {
                          if (_registrationType != 'Kelompok') return null;
                          final value = int.tryParse(v?.trim() ?? '');
                          if (value == null || value < 1) {
                            return 'Masukkan jumlah anggota yang valid';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 15),
                    ],

                    TextFormField(
                      controller: _titleController,
                      decoration: _inputDecoration(
                        'Judul Match',
                        Icons.title,
                        hint: _registrationType == 'Kelompok'
                            ? 'Contoh: Cari lawan futsal malam ini'
                            : 'Contoh: Cari pemain futsal malam ini',
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Isi judul match terlebih dahulu'
                          : null,
                    ),
                    const SizedBox(height: 15),

                    TextFormField(
                      controller: _jmlPemainController,
                      keyboardType: TextInputType.number,
                      decoration: _inputDecoration(
                        _registrationType == 'Kelompok'
                            ? 'Target Total Slot Kelompok (termasuk host)'
                            : 'Target Total Pemain (termasuk host)',
                        Icons.groups,
                      ),
                      validator: (v) {
                        final value = int.tryParse(v?.trim() ?? '');
                        if (value == null) return 'Masukkan angka yang valid';
                        if (value < 2 || value > 99) {
                          return 'Jumlah slot harus 2 sampai 99';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 15),

                    DropdownButtonFormField<String>(
                      initialValue: _level,
                      decoration: _inputDecoration(
                        'Level Permainan',
                        Icons.signal_cellular_alt,
                      ),
                      items:
                          const [
                                'Santai',
                                'Pemula',
                                'Menengah',
                                'Mahir',
                                'Kompetitif',
                              ]
                              .map(
                                (e) =>
                                    DropdownMenuItem(value: e, child: Text(e)),
                              )
                              .toList(),
                      onChanged: (value) =>
                          setState(() => _level = value ?? 'Santai'),
                    ),
                    const SizedBox(height: 15),

                    const Text(
                      'Biaya Bermain',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _selectCard(
                            selected: _biayaMode == 'Gratis',
                            title: 'Gratis',
                            subtitle: 'Tanpa biaya patungan',
                            icon: Icons.volunteer_activism_outlined,
                            onTap: () => setState(() {
                              _biayaMode = 'Gratis';
                              _biayaController.clear();
                            }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _selectCard(
                            selected: _biayaMode == 'Patungan',
                            title: 'Patungan',
                            subtitle: 'Bagi biaya per pemain',
                            icon: Icons.payments_outlined,
                            onTap: () => setState(() {
                              _biayaMode = 'Patungan';
                              _syncSuggestedCost();
                            }),
                          ),
                        ),
                      ],
                    ),

                    if (_biayaMode == 'Patungan') ...[
                      TextFormField(
                        controller: _biayaController,
                        keyboardType: TextInputType.number,
                        decoration: _inputDecoration(
                          'Biaya per Pemain',
                          Icons.payments_outlined,
                          hint: _suggestedCost > 0
                              ? _suggestedCost.toString()
                              : 'Contoh: 50000',
                        ),
                        validator: (v) {
                          if (_biayaMode != 'Patungan') return null;
                          final value = int.tryParse(v?.trim() ?? '');
                          if (value == null || value <= 0) {
                            return 'Masukkan nominal patungan';
                          }
                          return null;
                        },
                      ),
                      if (_suggestedCost > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Saran otomatis: ${_idr.format(_suggestedCost)} / pemain dari total booking.',
                            style: TextStyle(
                              fontSize: 12,
                              color: context.appColors.textSecondary,
                            ),
                          ),
                        ),
                      const SizedBox(height: 15),
                    ] else
                      const SizedBox(height: 8),

                    TextFormField(
                      controller: _contactController,
                      keyboardType: TextInputType.phone,
                      decoration: _inputDecoration(
                        'WhatsApp Host (opsional)',
                        Icons.phone_outlined,
                        hint: '08xxxxxxxxxx',
                      ),
                    ),
                    const SizedBox(height: 15),

                    TextFormField(
                      controller: _descController,
                      maxLines: 3,
                      decoration: _inputDecoration(
                        'Deskripsi / Aturan',
                        Icons.description_outlined,
                        hint:
                            'Level, aturan, biaya bayar di venue, datang 15 menit lebih awal...',
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: context.appColors.surface,
            boxShadow: [
              BoxShadow(
                color: Color(0x12000000),
                blurRadius: 10,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _isSubmitting ? null : _submitData,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFB7E3C5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              child: Text(
                _isSubmitting
                    ? 'Menyimpan...'
                    : (_isEdit ? 'Simpan Perubahan' : 'Simpan Match'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

