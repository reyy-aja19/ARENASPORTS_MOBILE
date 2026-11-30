import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../constants/indonesia_regions.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';

/// Pengajuan pengelola venue sesuai alur web (`/venue-application`).
class RequestAdminScreen extends StatefulWidget {
  const RequestAdminScreen({super.key});

  @override
  State<RequestAdminScreen> createState() => _RequestAdminScreenState();
}

class _RequestAdminScreenState extends State<RequestAdminScreen> {
  static const List<String> _sportOptions = [
    'Badminton',
    'Futsal'
  ];

  static const List<String> _businessTypeOptions = [
    'Perseorangan',
    'CV',
    'PT',
    'UD',
    'Koperasi',
    'Firma',
    'Yayasan',
    'Lainnya',
  ];

  static const List<String> _operatingHoursOptions = [
    '06:00 - 22:00',
    '07:00 - 22:00',
    '08:00 - 22:00',
    '08:00 - 23:00',
    '09:00 - 22:00',
    '24 Jam',
    'Lainnya',
  ];

  static const Map<String, String> _documentLabels = {
    'identity_document': 'Identitas Pemohon',
    'ownership_document': 'Bukti Kepemilikan',
    'lease_document': 'Perjanjian Sewa',
    'authorization_document': 'Surat Kuasa/Penunjukan',
    'business_license': 'NIB atau Izin Usaha',
    'venue_exterior_photo': 'Foto Tampak Depan',
    'venue_interior_photo': 'Foto Bagian Dalam',
  };

  final _applicantName = TextEditingController();
  final _applicantPhone = TextEditingController();
  final _identityNumber = TextEditingController();
  final _ownerAddress = TextEditingController();
  final _companyName = TextEditingController();
  final _businessTypeOther = TextEditingController();
  final _nib = TextEditingController();
  final _companyAddress = TextEditingController();
  final _companyPhone = TextEditingController();
  final _companyDescription = TextEditingController();
  final _venueName = TextEditingController();
  final _address = TextEditingController();
  final _contactPhone = TextEditingController();
  final _description = TextEditingController();
  final _googleMapsUrl = TextEditingController();
  final _operatingHoursOther = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _facilities = TextEditingController();

  final ImagePicker _picker = ImagePicker();

  final Set<String> _sports = {};
  final Map<String, String> _documents = {};
  final List<String> _courtPhotos = [];
  final Set<String> _existingDocumentTypes = {};

  String _relationship = 'owner';
  String _ownershipType = 'Milik Sendiri';
  String? _selectedProvince;
  String? _selectedCity;
  String _businessTypeSelection = 'Perseorangan';
  String _operatingHoursSelection = '08:00 - 22:00';
  bool _acceptedTerms = false;

  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _canSubmit = true;
  String? _error;
  Map<String, dynamic>? _application;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _applicantName,
      _applicantPhone,
      _identityNumber,
      _ownerAddress,
      _companyName,
      _businessTypeOther,
      _nib,
      _companyAddress,
      _companyPhone,
      _companyDescription,
      _venueName,
      _address,
      _contactPhone,
      _description,
      _googleMapsUrl,
      _operatingHoursOther,
      _latitude,
      _longitude,
      _facilities,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final data = await ApiService.instance.venueApplication();
      final user = await SessionService.currentUser();
      if (!mounted) return;

      final application = data['application'] is Map
          ? Map<String, dynamic>.from(data['application'] as Map)
          : null;

      setState(() {
        _application = application;
        _canSubmit = data['can_submit'] != false;
        _existingDocumentTypes
          ..clear()
          ..addAll(_documentTypesFrom(application));
        _prefill(application, user: user);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Gagal memuat pengajuan: $e';
        _isLoading = false;
      });
    }
  }

  List<String> _documentTypesFrom(Map<String, dynamic>? application) {
    if (application == null) return const [];
    final documents = application['documents'];
    if (documents is! List) return const [];
    return documents
        .whereType<Map>()
        .map((item) => item['document_type']?.toString() ?? '')
        .where((value) => value.isNotEmpty)
        .toList();
  }

  void _prefill(Map<String, dynamic>? application, {Map<String, dynamic>? user}) {
    final userName = user?['name']?.toString().trim() ?? '';
    final userPhone = user?['phone']?.toString().trim() ?? '';

    if (application == null) {
      if (_applicantName.text.trim().isEmpty && userName.isNotEmpty) {
        _applicantName.text = userName;
      }
      if (_applicantPhone.text.trim().isEmpty && userPhone.isNotEmpty) {
        _applicantPhone.text = userPhone;
      }
      return;
    }

    String text(String key) => application[key]?.toString().trim() ?? '';
    String firstText(List<String> keys) {
      for (final key in keys) {
        final value = text(key);
        if (value.isNotEmpty) return value;
      }
      return '';
    }

    _applicantName.text = firstText(['applicant_name', 'name', 'pemohon_name']);
    if (_applicantName.text.trim().isEmpty && userName.isNotEmpty) {
      _applicantName.text = userName;
    }

    _venueName.text = text('venue_name');
    _address.text = text('address');
    _contactPhone.text = text('contact_phone');
    _description.text = text('description');
    _googleMapsUrl.text = text('google_maps_url');
    _companyName.text = text('company_name');
    _applicantPhone.text = text('applicant_phone');
    if (_applicantPhone.text.trim().isEmpty && userPhone.isNotEmpty) {
      _applicantPhone.text = userPhone;
    }
    _identityNumber.text = text('identity_number');
    _ownerAddress.text = text('owner_address');
    _nib.text = text('nib');
    _companyAddress.text = text('company_address');
    _companyPhone.text = text('company_phone');
    _companyDescription.text = text('company_description');
    _latitude.text = text('latitude');
    _longitude.text = text('longitude');

    _selectedProvince = _normalizeRegionValue(text('province'), indonesiaProvinces);
    final cities = citiesForProvince(_selectedProvince);
    _selectedCity = _normalizeRegionValue(text('city'), cities);

    final businessType = text('business_type');
    if (_businessTypeOptions.contains(businessType)) {
      _businessTypeSelection = businessType;
      _businessTypeOther.clear();
    } else if (businessType.isNotEmpty) {
      _businessTypeSelection = 'Lainnya';
      _businessTypeOther.text = businessType;
    }

    final operatingHours = text('operating_hours');
    if (operatingHours.isNotEmpty) {
      if (_operatingHoursOptions.contains(operatingHours)) {
        _operatingHoursSelection = operatingHours;
        _operatingHoursOther.clear();
      } else {
        _operatingHoursSelection = 'Lainnya';
        _operatingHoursOther.text = operatingHours;
      }
    }

    final relationship = text('applicant_relationship');
    if (['owner', 'manager', 'representative'].contains(relationship)) {
      _relationship = relationship;
    }

    final ownership = text('ownership_type');
    if (['Milik Sendiri', 'Sewa'].contains(ownership)) {
      _ownershipType = ownership;
    }

    final sports = application['sports'];
    if (sports is List) {
      _sports
        ..clear()
        ..addAll(sports.map((item) => item.toString()).where((e) => e.isNotEmpty));
    }

    final facilities = application['facilities'];
    if (facilities is List) {
      _facilities.text = facilities.map((item) => item.toString()).where((e) => e.isNotEmpty).join(', ');
    } else if (facilities is String) {
      _facilities.text = facilities;
    }
  }

  String? _normalizeRegionValue(String value, List<String> options) {
    if (value.isEmpty) return null;
    if (options.contains(value)) return value;
    final lower = value.toLowerCase();
    for (final option in options) {
      if (option.toLowerCase() == lower) return option;
    }
    return value; // keep legacy/custom value; UI will add it as fallback option
  }

  String _messageFor(Object error) {
    if (error is ApiException) return error.message;
    return 'Terjadi kesalahan: $error';
  }

  void _showSnackBar(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<String?> _pickImage({bool useCamera = false}) async {
    try {
      final file = await _picker.pickImage(
        source: useCamera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      return file?.path;
    } catch (e) {
      if (mounted) {
        _showSnackBar('Gagal memilih file: $e', Colors.red);
      }
      return null;
    }
  }

  Future<void> _chooseDocument(String key) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Pilih dari galeri'),
                onTap: () => Navigator.pop(context, 'gallery'),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Ambil foto'),
                onTap: () => Navigator.pop(context, 'camera'),
              ),
            ],
          ),
        );
      },
    );

    if (choice == null || !mounted) return;

    final path = await _pickImage(useCamera: choice == 'camera');
    if (path == null || !mounted) return;

    setState(() => _documents[key] = path);
  }

  Future<void> _addCourtPhotos() async {
    if (_courtPhotos.length >= 8) {
      _showSnackBar('Maksimal 8 foto lapangan.', Colors.orange);
      return;
    }

    final path = await _pickImage();
    if (path == null || !mounted) return;

    setState(() => _courtPhotos.add(path));
  }

  String get _resolvedBusinessType {
    if (_businessTypeSelection == 'Lainnya') {
      return _businessTypeOther.text.trim();
    }
    return _businessTypeSelection.trim();
  }

  String get _resolvedOperatingHours {
    if (_operatingHoursSelection == 'Lainnya') {
      return _operatingHoursOther.text.trim();
    }
    return _operatingHoursSelection.trim();
  }

  Future<void> _submit() async {
    final validation = _validate();
    if (validation != null) {
      _showSnackBar(validation, Colors.red);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final fields = <String, dynamic>{
        'applicant_name': _applicantName.text.trim(),
        'applicant_phone': _applicantPhone.text.trim(),
        'applicant_relationship': _relationship,
        if (_identityNumber.text.trim().isNotEmpty)
          'identity_number': _identityNumber.text.trim(),
        'owner_address': _ownerAddress.text.trim(),
        'accepted_terms': _acceptedTerms,
        'company_name': _companyName.text.trim(),
        'business_type': _resolvedBusinessType,
        if (_nib.text.trim().isNotEmpty) 'nib': _nib.text.trim(),
        'company_address': _companyAddress.text.trim(),
        'city': (_selectedCity ?? '').trim(),
        'province': (_selectedProvince ?? '').trim(),
        'company_phone': _companyPhone.text.trim(),
        if (_companyDescription.text.trim().isNotEmpty)
          'company_description': _companyDescription.text.trim(),
        'venue_name': _venueName.text.trim(),
        'address': _address.text.trim(),
        'contact_phone': _contactPhone.text.trim(),
        'description': _description.text.trim(),
        'sports': _sports.toList(),
        'ownership_type': _ownershipType,
        if (_googleMapsUrl.text.trim().isNotEmpty)
          'google_maps_url': _googleMapsUrl.text.trim(),
        'operating_hours': _resolvedOperatingHours,
        if (_latitude.text.trim().isNotEmpty) 'latitude': _latitude.text.trim(),
        if (_longitude.text.trim().isNotEmpty)
          'longitude': _longitude.text.trim(),
        'facilities': _facilitiesList(),
      };

      await ApiService.instance.submitVenueApplication(
        fields: fields,
        documentPaths: Map<String, String>.from(_documents),
        courtPhotos: List<String>.from(_courtPhotos),
      );

      if (!mounted) return;
      _showSnackBar(
        'Pengajuan venue berhasil dikirim dan menunggu verifikasi Superadmin.',
        const Color(0xFF00A32A),
      );
      _clearDraft();
      await _load();
    } catch (e) {
      if (mounted) _showSnackBar(_messageFor(e), Colors.red);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  List<String> _facilitiesList() {
    return _facilities.text
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  bool _hasDocument(String type) {
    if (_existingDocumentTypes.contains(type)) return true;
    // API dapat mengembalikan key atau label; dukung keduanya.
    final label = _documentLabels[type];
    if (label != null && _existingDocumentTypes.contains(label)) return true;
    final key = _documentLabels.entries
        .where((entry) => entry.value == type)
        .map((entry) => entry.key)
        .cast<String?>()
        .firstWhere((_) => true, orElse: () => null);
    if (key != null && _existingDocumentTypes.contains(key)) return true;
    return false;
  }

  String? _validate() {
    bool empty(TextEditingController controller) =>
        controller.text.trim().isEmpty;

    if (empty(_applicantName)) return 'Nama pemohon wajib diisi.';
    if (empty(_applicantPhone)) return 'Nomor HP pemohon wajib diisi.';
    if (empty(_ownerAddress)) return 'Alamat pemohon wajib diisi.';
    if (empty(_companyName)) return 'Nama badan usaha wajib diisi.';
    if (_resolvedBusinessType.isEmpty) {
      return _businessTypeSelection == 'Lainnya'
          ? 'Jenis usaha lainnya wajib diisi.'
          : 'Jenis usaha wajib dipilih.';
    }
    if (empty(_companyAddress)) return 'Alamat usaha wajib diisi.';
    if ((_selectedProvince ?? '').trim().isEmpty) return 'Provinsi wajib dipilih.';
    if ((_selectedCity ?? '').trim().isEmpty) return 'Kota/kabupaten wajib dipilih.';
    if (empty(_companyPhone)) return 'Nomor telepon usaha wajib diisi.';
    if (empty(_venueName)) return 'Nama venue wajib diisi.';
    if (empty(_address)) return 'Alamat venue wajib diisi.';
    if (empty(_contactPhone)) return 'Nomor kontak venue wajib diisi.';
    if (empty(_description)) return 'Deskripsi venue wajib diisi.';
    if (_sports.isEmpty) return 'Pilih minimal satu cabang olahraga.';
    if (_resolvedOperatingHours.isEmpty) {
      return _operatingHoursSelection == 'Lainnya'
          ? 'Jam operasional lainnya wajib diisi.'
          : 'Jam operasional wajib dipilih.';
    }
    if (!_acceptedTerms) {
      return 'Kamu harus menyetujui pernyataan tanggung jawab.';
    }

    if (!_hasDocument('Identitas Pemohon') &&
        !_documents.containsKey('identity_document')) {
      return 'Lampirkan identitas pemohon.';
    }

    final ownershipDocument = _ownershipType == 'Sewa'
        ? 'lease_document'
        : 'ownership_document';
    final ownershipLabel = _ownershipType == 'Sewa'
        ? 'Perjanjian Sewa'
        : 'Bukti Kepemilikan';
    if (!_hasDocument(ownershipLabel) &&
        !_documents.containsKey(ownershipDocument)) {
      return 'Lampirkan $ownershipLabel.';
    }

    final needsAuthorization =
        _relationship == 'manager' || _relationship == 'representative';
    if (needsAuthorization &&
        !_hasDocument('Surat Kuasa/Penunjukan') &&
        !_documents.containsKey('authorization_document')) {
      return 'Lampirkan surat kuasa atau penunjukan.';
    }

    if (!_hasDocument('Foto Tampak Depan') &&
        !_documents.containsKey('venue_exterior_photo')) {
      return 'Lampirkan foto tampak depan venue.';
    }
    if (!_hasDocument('Foto Bagian Dalam') &&
        !_documents.containsKey('venue_interior_photo')) {
      return 'Lampirkan foto bagian dalam venue.';
    }
    if (!_hasDocument('Foto Fasilitas Lapangan') && _courtPhotos.isEmpty) {
      return 'Lampirkan minimal satu foto fasilitas lapangan.';
    }

    return null;
  }

  void _clearDraft() {
    _identityNumber.clear();
    _ownerAddress.clear();
    _nib.clear();
    _companyAddress.clear();
    _companyPhone.clear();
    _companyDescription.clear();
    _businessTypeOther.clear();
    _operatingHoursOther.clear();
    _documents.clear();
    _courtPhotos.clear();
    _acceptedTerms = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text('Pengajuan Pengelola Venue'),
        backgroundColor: Colors.white,
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF00A32A)),
      );
    }

    if (_error != null && _application == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 56, color: Colors.grey),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (!_canSubmit) {
      return _buildStatusView();
    }

    return _buildForm();
  }

  Widget _buildStatusView() {
    final application = _application ?? const <String, dynamic>{};
    final status = application['status']?.toString() ?? 'pending';
    final note = application['admin_note']?.toString();
    final histories = application['histories'];
    final documents = application['documents'];

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.storefront_outlined,
                      color: Color(0xFF00A32A),
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        application['venue_name']?.toString() ??
                            'Pengajuan Venue',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    _statusBadge(status),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  _statusMessage(status),
                  style: TextStyle(color: Colors.grey.shade700, height: 1.5),
                ),
                if (note != null && note.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF4E5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Catatan Superadmin',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(note),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (documents is List && documents.isNotEmpty) ...[
            const SizedBox(height: 18),
            _sectionCard(
              title: 'Dokumen Terunggah',
              children: documents.whereType<Map>().map((document) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.description_outlined,
                    color: Color(0xFF00A32A),
                  ),
                  title: Text(document['document_type']?.toString() ?? '-'),
                  subtitle: Text(document['original_name']?.toString() ?? ''),
                );
              }).toList(),
            ),
          ],
          if (histories is List && histories.isNotEmpty) ...[
            const SizedBox(height: 18),
            _sectionCard(
              title: 'Riwayat Pengajuan',
              children: histories.whereType<Map>().map((history) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history, color: Color(0xFF00A32A)),
                  title: Text(
                    '${_statusLabel(history['from_status']?.toString())} → '
                    '${_statusLabel(history['to_status']?.toString())}',
                  ),
                  subtitle: Text(history['note']?.toString() ?? ''),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Muat Ulang Status'),
          ),
        ],
      ),
    );
  }

  Widget _buildForm() {
    final isRevision =
        _application?['status']?.toString().toLowerCase() == 'revision' ||
        _application?['status']?.toString() == 'Perlu Revisi';

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (isRevision)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4E5),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pengajuan perlu diperbaiki',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 4),
                Text(
                  'Perbarui data atau dokumen sesuai catatan Superadmin, lalu kirim ulang.',
                ),
              ],
            ),
          ),
        _sectionCard(
          title: 'Data Pemohon',
          children: [
            _textField(
              _applicantName,
              'Nama Pemohon',
              required: true,
            ),
            _textField(
              _applicantPhone,
              'Nomor HP/WhatsApp Pemohon',
              keyboardType: TextInputType.phone,
              required: true,
            ),
            _dropdownField<String>(
              label: 'Hubungan dengan Usaha',
              value: _relationship,
              items: const {
                'owner': 'Pemilik',
                'manager': 'Pengelola',
                'representative': 'Perwakilan',
              },
              onChanged: (value) => setState(() => _relationship = value!),
            ),
            _textField(_identityNumber, 'Nomor Identitas (opsional)'),
            _inlineDocumentPicker(
              'identity_document',
              required: true,
              hint:
                  'Unggah foto KTP/identitas pemohon yang jelas (JPG/PNG).',
            ),
            if (_relationship == 'manager' || _relationship == 'representative')
              _inlineDocumentPicker(
                'authorization_document',
                required: true,
                hint:
                    'Unggah surat kuasa/penunjukan jika Anda bukan pemilik langsung.',
              ),
            _textField(
              _ownerAddress,
              'Alamat Pemohon',
              maxLines: 2,
              required: true,
            ),
          ],
        ),
        _sectionCard(
          title: 'Data Usaha',
          children: [
            _textField(_companyName, 'Nama Badan Usaha', required: true),
            _dropdownField<String>(
              label: 'Jenis Usaha',
              value: _businessTypeSelection,
              items: {for (final t in _businessTypeOptions) t: t},
              onChanged: (value) => setState(() => _businessTypeSelection = value ?? _businessTypeSelection),
            ),
            if (_businessTypeSelection == 'Lainnya')
              _textField(
                _businessTypeOther,
                'Jenis Usaha Lainnya',
                required: true,
              ),
            _textField(_nib, 'NIB (opsional)'),
            _textField(
              _companyAddress,
              'Alamat Usaha',
              maxLines: 2,
              required: true,
            ),
            _regionDropdown(
              label: 'Provinsi',
              value: _selectedProvince,
              options: indonesiaProvinces,
              onChanged: (value) {
                setState(() {
                  _selectedProvince = value;
                  final cities = citiesForProvince(_selectedProvince);
                  if (_selectedCity != null && !cities.contains(_selectedCity)) {
                    _selectedCity = null;
                  }
                });
              },
            ),
            _regionDropdown(
              label: 'Kota/Kabupaten',
              value: _selectedCity,
              options: citiesForProvince(_selectedProvince),
              enabled: (_selectedProvince ?? '').isNotEmpty,
              hint: (_selectedProvince ?? '').isEmpty ? 'Pilih provinsi terlebih dahulu' : null,
              onChanged: (value) => setState(() => _selectedCity = value),
            ),
            _textField(
              _companyPhone,
              'Telepon Usaha',
              keyboardType: TextInputType.phone,
              required: true,
            ),
            _textField(
              _companyDescription,
              'Deskripsi Usaha (opsional)',
              maxLines: 3,
            ),
          ],
        ),
        _sectionCard(
          title: 'Data Venue',
          children: [
            _textField(_venueName, 'Nama Venue', required: true),
            _textField(_address, 'Alamat Venue', maxLines: 2, required: true),
            _textField(
              _contactPhone,
              'Nomor Kontak Venue',
              keyboardType: TextInputType.phone,
              required: true,
            ),
            _textField(
              _description,
              'Deskripsi Venue',
              maxLines: 3,
              required: true,
            ),
            const SizedBox(height: 8),
            const Text(
              'Cabang Olahraga',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _sportOptions.map((sport) {
                final selected = _sports.contains(sport);
                return FilterChip(
                  label: Text(sport),
                  selected: selected,
                  selectedColor: const Color(0xFFE6F5EA),
                  checkmarkColor: const Color(0xFF00A32A),
                  onSelected: (value) {
                    setState(() {
                      if (value) {
                        _sports.add(sport);
                      } else {
                        _sports.remove(sport);
                      }
                    });
                  },
                );
              }).toList(),
            ),
            _dropdownField<String>(
              label: 'Status Kepemilikan',
              value: _ownershipType,
              items: const {'Milik Sendiri': 'Milik Sendiri', 'Sewa': 'Sewa'},
              onChanged: (value) => setState(() => _ownershipType = value!),
            ),
            _inlineDocumentPicker(
              _ownershipType == 'Sewa'
                  ? 'lease_document'
                  : 'ownership_document',
              required: true,
              hint: _ownershipType == 'Sewa'
                  ? 'Unggah perjanjian sewa venue (JPG/PNG).'
                  : 'Unggah bukti kepemilikan venue (JPG/PNG).',
            ),
            _textField(_googleMapsUrl, 'Google Maps URL (opsional)'),
            _dropdownField<String>(
              label: 'Jam Operasional',
              value: _operatingHoursSelection,
              items: {for (final h in _operatingHoursOptions) h: h},
              onChanged: (value) => setState(() => _operatingHoursSelection = value ?? _operatingHoursSelection),
            ),
            if (_operatingHoursSelection == 'Lainnya')
              _textField(
                _operatingHoursOther,
                'Jam Operasional Lainnya',
                required: true,
                hint: 'Contoh: 07:00 - 23:00',
              ),
            _textField(
              _latitude,
              'Latitude (opsional)',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
            ),
            _textField(
              _longitude,
              'Longitude (opsional)',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
            ),
            _textField(
              _facilities,
              'Fasilitas (pisahkan dengan koma)',
              maxLines: 2,
            ),
            const SizedBox(height: 4),
            const Text(
              'Foto Venue',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _inlineDocumentPicker(
              'venue_exterior_photo',
              required: true,
              hint: 'Foto tampak depan venue (JPG/PNG).',
            ),
            _inlineDocumentPicker(
              'venue_interior_photo',
              required: true,
              hint: 'Foto bagian dalam/fasilitas utama venue (JPG/PNG).',
            ),
          ],
        ),
        _sectionCard(
          title: 'Dokumen Usaha Tambahan',
          children: [
            _inlineDocumentPicker(
              'business_license',
              hint:
                  'Opsional. Unggah NIB/izin usaha jika ada (JPG/PNG).',
            ),
          ],
        ),
        _sectionCard(
          title: 'Foto Fasilitas Lapangan',
          children: [
            if (_courtPhotos.isNotEmpty)
              SizedBox(
                height: 90,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _courtPhotos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    return Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            File(_courtPhotos[index]),
                            width: 90,
                            height: 90,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stack) =>
                                const Icon(Icons.image_not_supported),
                          ),
                        ),
                        Positioned(
                          top: 2,
                          right: 2,
                          child: GestureDetector(
                            onTap: () =>
                                setState(() => _courtPhotos.removeAt(index)),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _addCourtPhotos,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text('Tambah Foto (${_courtPhotos.length}/8)'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _acceptedTerms,
          onChanged: (value) => setState(() => _acceptedTerms = value ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'Saya bertanggung jawab atas kebenaran data dan dokumen yang diajukan.',
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            onPressed: _isSubmitting ? null : _submit,
            icon: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.send),
            label: Text(_isSubmitting ? 'Mengirim...' : 'Kirim Pengajuan'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00A32A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _inlineDocumentPicker(
    String key, {
    bool required = false,
    String? hint,
  }) {
    final label = _documentLabels[key] ?? key;
    final picked = _documents[key];
    final exists = _hasDocument(label);
    final hasFile = picked != null || exists;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: hasFile ? const Color(0xFFF3FBF5) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasFile ? const Color(0xFFB7E4C7) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                hasFile ? Icons.task_alt_rounded : Icons.upload_file_outlined,
                color: hasFile ? const Color(0xFF00A32A) : Colors.grey.shade600,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  required ? '$label *' : label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E2A2B),
                  ),
                ),
              ),
              if (required && !hasFile)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Wajib',
                    style: TextStyle(
                      color: Color(0xFFE65100),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            picked != null
                ? _fileName(picked)
                : exists
                ? 'Sudah diunggah sebelumnya. Kamu bisa ganti jika perlu.'
                : hint ?? 'Unggah foto/scan jelas (JPG/PNG).',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade700,
              height: 1.35,
            ),
          ),
          if (picked != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.file(
                File(picked),
                height: 120,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  height: 72,
                  color: const Color(0xFFEFF3F6),
                  alignment: Alignment.center,
                  child: const Icon(Icons.image_outlined, color: Colors.grey),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _chooseDocument(key),
                icon: Icon(
                  picked != null || exists
                      ? Icons.change_circle_outlined
                      : Icons.file_upload_outlined,
                  size: 18,
                ),
                label: Text(picked != null || exists ? 'Ganti File' : 'Pilih File'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF00A32A),
                  side: const BorderSide(color: Color(0xFFB7E4C7)),
                ),
              ),
              if (picked != null)
                TextButton.icon(
                  onPressed: () => setState(() => _documents.remove(key)),
                  icon: const Icon(Icons.close, size: 18),
                  label: const Text('Hapus'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red.shade600,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _fileName(String path) {
    final parts = path.split(RegExp(r'[\\/]'));
    return parts.isEmpty ? path : parts.last;
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E2A2B),
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    bool required = false,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          hintText: hint,
          alignLabelWithHint: maxLines > 1,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  Widget _dropdownField<T>({
    required String label,
    required T value,
    required Map<T, String> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        items: items.entries
            .map(
              (entry) => DropdownMenuItem<T>(
                value: entry.key,
                child: Text(entry.value),
              ),
            )
            .toList(),
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: '$label *',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  Widget _regionDropdown({
    required String label,
    required String? value,
    required List<String> options,
    required ValueChanged<String?> onChanged,
    bool enabled = true,
    String? hint,
  }) {
    final items = <String>[...options];
    if (value != null && value.isNotEmpty && !items.contains(value)) {
      items.insert(0, value);
    }
    final effectiveValue = (value != null && items.contains(value)) ? value : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DropdownButtonFormField<String>(
        initialValue: effectiveValue,
        isExpanded: true,
        items: items
            .map(
              (item) => DropdownMenuItem<String>(
                value: item,
                child: Text(item, overflow: TextOverflow.ellipsis),
              ),
            )
            .toList(),
        onChanged: enabled ? onChanged : null,
        decoration: InputDecoration(
          labelText: '$label *',
          hintText: hint,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  Widget _statusBadge(String status) {
    final label = _statusLabel(status);
    final color = switch (status.toLowerCase()) {
      'approved' => const Color(0xFF00A32A),
      'rejected' => Colors.red,
      'revision' => Colors.orange,
      _ => Colors.blueGrey,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }

  String _statusLabel(String? status) {
    return switch (status?.toLowerCase()) {
      'pending' || 'menunggu' => 'Menunggu Verifikasi',
      'revision' || 'perlu revisi' => 'Perlu Revisi',
      'approved' => 'Disetujui',
      'rejected' => 'Ditolak',
      null || '' => '-',
      _ => status!,
    };
  }

  String _statusMessage(String status) {
    return switch (status.toLowerCase()) {
      'revision' || 'perlu revisi' =>
        'Pengajuan kamu perlu diperbaiki. Periksa catatan Superadmin di bawah.',
      'approved' =>
        'Selamat! Pengajuan venue kamu disetujui. Silakan masuk kembali untuk mengakses menu pengelola venue.',
      'rejected' =>
        'Pengajuan venue kamu ditolak. Kamu masih dapat mengajukan ulang melalui aplikasi.',
      _ =>
        'Pengajuan kamu sedang menunggu pemeriksaan Superadmin. Kamu akan menerima notifikasi saat status diperbarui.',
    };
  }
}
