import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/venue_location_picker_dialog.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/indonesia_regions.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../services/venue_geocoding_service.dart';
import '../widgets/skeleton_loading.dart';
import '../services/venue_application_draft_service.dart';

class RequestAdminScreen extends StatefulWidget {
  const RequestAdminScreen({super.key});

  @override
  State<RequestAdminScreen> createState() => _RequestAdminScreenState();
}

class _RequestAdminScreenState extends State<RequestAdminScreen>
    with TickerProviderStateMixin {
  static const Color _green = AppColors.primary;
  static const Color _dark = AppColors.textPrimary;
  static const Color _bg = AppColors.background;
  static const Color _muted = Color(0xFF6B7280);

  static const List<String> _allowedSportOptions = ['Badminton', 'Futsal'];
  final List<String> _sportOptions = ['Badminton', 'Futsal'];
  static const List<String> _businessTypeOptions = [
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

  final _pageController = PageController();
  final _picker = ImagePicker();

  // Controllers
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
  final _locationSearchCtrl = TextEditingController();
  bool _searchingLocation = false;
  List<VenueGeocodeResult> _locationResults = const [];
  String? _locationSearchError;
  final Set<String> _sports = {};
  final Map<String, String> _documents = {};
  final Set<String> _existingDocumentTypes = {};

  static const List<String> _defaultFacilityOptions = [
    'Parkir',
    'Toilet',
    'Mushola',
    'WiFi',
    'Kantin',
    'Ruang Ganti',
    'Ruang Tunggu',
    'Tribun',
    'Loker',
    'Shower',
    'P3K',
  ];
  final List<String> _facilityOptions = [..._defaultFacilityOptions];
  final Set<String> _selectedFacilities = {};

  String _relationship = 'owner';
  String _ownershipType = 'Milik Sendiri';
  String? _selectedProvince;
  String? _selectedCity;
  String _entityType = 'Perorangan';
  String _businessTypeSelection = 'PT';
  String _operatingHoursSelection = '08:00 - 22:00';
  bool _acceptedTerms = false;

  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _canSubmit = true;
  bool _showForm = false;
  String? _error;
  Map<String, dynamic>? _application;
  int? _userId;

  int _currentStep = 0;
  Timer? _draftDebounce;
  bool _draftLoaded = false;
  DateTime? _lastDraftSavedAt;

  late final AnimationController _pulseController;

  List<_StepDef> get _steps => const [
    _StepDef('Pemohon', Icons.person_outline_rounded),
    _StepDef('Usaha', Icons.business_outlined),
    _StepDef('Venue', Icons.storefront_outlined),
    _StepDef('Dokumen', Icons.upload_file_outlined),
    _StepDef('Kirim', Icons.fact_check_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _attachDraftListeners();
    _load();
  }

  @override
  void dispose() {
    _draftDebounce?.cancel();
    _pulseController.dispose();
    _pageController.dispose();
    for (final c in [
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
      _locationSearchCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _attachDraftListeners() {
    for (final c in [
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
      _locationSearchCtrl,
    ]) {
      c.addListener(_scheduleDraftSave);
    }
  }

  void _scheduleDraftSave() {
    if (!_canSubmit || !_draftLoaded) return;
    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  Future<void> _saveDraft() async {
    if (!_canSubmit) return;
    final data = _draftMap();
    await VenueApplicationDraftService.save(_userId, data);
    if (mounted) setState(() => _lastDraftSavedAt = DateTime.now());
  }

  Map<String, dynamic> _draftMap() => {
    'applicant_name': _applicantName.text,
    'applicant_phone': _applicantPhone.text,
    'identity_number': _identityNumber.text,
    'owner_address': _ownerAddress.text,
    'company_name': _companyName.text,
    'entity_type': _entityType,
    'business_type_selection': _businessTypeSelection,
    'business_type_other': _businessTypeOther.text,
    'nib': _nib.text,
    'company_address': _companyAddress.text,
    'company_phone': _companyPhone.text,
    'company_description': _companyDescription.text,
    'venue_name': _venueName.text,
    'address': _address.text,
    'contact_phone': _contactPhone.text,
    'description': _description.text,
    'google_maps_url': _googleMapsUrl.text,
    'operating_hours_selection': _operatingHoursSelection,
    'operating_hours_other': _operatingHoursOther.text,
    'latitude': _latitude.text,
    'longitude': _longitude.text,
    'facilities': _selectedFacilities.join(', '),
    'relationship': _relationship,
    'ownership_type': _ownershipType,
    'selected_province': _selectedProvince,
    'selected_city': _selectedCity,
    'sports': _sports.toList(),
    'documents': _documents,
    'accepted_terms': _acceptedTerms,
    'current_step': _currentStep,
  };

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final data = await ApiService.instance.venueApplication();
      final user = await SessionService.currentUser();
      _userId = await SessionService.userId();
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
      if (_canSubmit) {
        await _tryRestoreDraft(application == null);
      } else {
        _draftLoaded = true;
      }
    } catch (e) {
      if (!mounted) return;
      // Kompatibilitas: beberapa backend lama mengembalikan 404 saat belum ada pengajuan.
      if (e is ApiException && e.statusCode == 404) {
        final user = await SessionService.currentUser();
        _userId = await SessionService.userId();
        if (!mounted) return;
        setState(() {
          _application = null;
          _canSubmit = true;
          _existingDocumentTypes.clear();
          _prefill(null, user: user);
          _error = null;
          _isLoading = false;
        });
        await _tryRestoreDraft(true);
        return;
      }
      setState(() {
        _error = e is ApiException ? e.message : 'Gagal memuat pengajuan: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _tryRestoreDraft(bool isNewApplication) async {
    final draft = await VenueApplicationDraftService.load(_userId);
    if (!mounted) return;
    if (draft == null) {
      setState(() => _draftLoaded = true);
      return;
    }
    final savedAt = draft['saved_at']?.toString();
    final shouldRestore = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lanjutkan draft?'),
        content: Text(
          'Ditemukan draft pengajuan yang tersimpan${savedAt != null ? ' ($savedAt)' : ''}. Lanjutkan draft ini?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Mulai Baru'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _green,
              foregroundColor: Colors.white,
            ),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (shouldRestore == true) {
      _applyDraft(draft);
      _draftLoaded = true;
      setState(() {});
    } else {
      await VenueApplicationDraftService.clear(_userId);
      if (mounted) setState(() => _draftLoaded = true);
    }
  }

  void _applyDraft(Map<String, dynamic> draft) {
    String s(String k) => draft[k]?.toString() ?? '';
    _applicantName.text = s('applicant_name');
    _applicantPhone.text = s('applicant_phone');
    _identityNumber.text = s('identity_number');
    _ownerAddress.text = s('owner_address');
    _companyName.text = s('company_name');
    final ent = s('entity_type');
    _entityType = (ent == 'Badan Usaha' || ent == 'Perorangan')
        ? ent
        : _entityType;
    final bt = s('business_type_selection');
    _businessTypeSelection = bt.isNotEmpty ? bt : _businessTypeSelection;
    _businessTypeOther.text = s('business_type_other');
    _nib.text = s('nib');
    _companyAddress.text = s('company_address');
    _companyPhone.text = s('company_phone');
    _companyDescription.text = s('company_description');
    _venueName.text = s('venue_name');
    _address.text = s('address');
    _contactPhone.text = s('contact_phone');
    _description.text = s('description');
    _googleMapsUrl.text = s('google_maps_url');
    _operatingHoursSelection = s('operating_hours_selection').isNotEmpty
        ? s('operating_hours_selection')
        : _operatingHoursSelection;
    _operatingHoursOther.text = s('operating_hours_other');
    _latitude.text = s('latitude');
    _longitude.text = s('longitude');
    _setFacilitiesFrom(s('facilities'));
    _relationship = s('relationship').isNotEmpty
        ? s('relationship')
        : _relationship;
    _ownershipType = s('ownership_type').isNotEmpty
        ? s('ownership_type')
        : _ownershipType;
    _selectedProvince = draft['selected_province']?.toString();
    _selectedCity = draft['selected_city']?.toString();
    final sports = draft['sports'];
    if (sports is List) {
      _sports
        ..clear()
        ..addAll(sports.map((e) => e.toString()));
    }
    final docs = draft['documents'];
    if (docs is Map) {
      _documents
        ..clear()
        ..addAll(docs.map((k, v) => MapEntry(k.toString(), v.toString())));
    }
    _acceptedTerms = draft['accepted_terms'] == true;
    final step = draft['current_step'];
    if (step is int && step >= 0 && step < _steps.length) _currentStep = step;
  }

  // ---- Prefill from server application (same as old) ----
  List<String> _documentTypesFrom(Map<String, dynamic>? application) {
    if (application == null) return const [];
    final documents = application['documents'];
    if (documents is! List) return const [];
    return documents
        .whereType<Map>()
        .map((item) => item['document_type']?.toString() ?? '')
        .where((v) => v.isNotEmpty)
        .toList();
  }

  void _prefill(
    Map<String, dynamic>? application, {
    Map<String, dynamic>? user,
  }) {
    final userName = user?['name']?.toString().trim() ?? '';
    final userPhone = user?['phone']?.toString().trim() ?? '';
    if (application == null) {
      if (_applicantName.text.trim().isEmpty && userName.isNotEmpty) {
        _applicantName.text = userName;
      }
      if (_applicantPhone.text.trim().isEmpty && userPhone.isNotEmpty) {
        _applicantPhone.text = userPhone;
      }
      _entityType = 'Perorangan';
      return;
    }
    String text(String key) => application[key]?.toString().trim() ?? '';
    String firstText(List<String> keys) {
      for (final k in keys) {
        final v = text(k);
        if (v.isNotEmpty) return v;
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
    _selectedProvince = _normalizeRegionValue(
      text('province'),
      indonesiaProvinces,
    );
    final cities = citiesForProvince(_selectedProvince);
    _selectedCity = _normalizeRegionValue(text('city'), cities);
    final businessType = text('business_type');
    final entityTypeRaw = text('entity_type').toLowerCase();
    if (entityTypeRaw == 'badan usaha') {
      _entityType = 'Badan Usaha';
    } else if (entityTypeRaw == 'perorangan' ||
        businessType.toLowerCase() == 'perorangan' ||
        businessType.isEmpty) {
      _entityType = 'Perorangan';
    } else {
      _entityType = 'Badan Usaha';
    }
    if (_businessTypeOptions.contains(businessType)) {
      _businessTypeSelection = businessType;
      _businessTypeOther.clear();
    } else if (businessType.isNotEmpty &&
        businessType.toLowerCase() != 'perorangan') {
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
        ..addAll(sports.map((e) => e.toString()).where((e) => e.isNotEmpty));
    }
    _setFacilitiesFrom(application['facilities']);
  }

  void _setFacilitiesFrom(dynamic raw) {
    final items = <String>[];
    if (raw is List) {
      items.addAll(
        raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty),
      );
    } else if (raw is String) {
      items.addAll(
        raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty),
      );
    }
    if (items.isEmpty) return;
    _selectedFacilities
      ..clear()
      ..addAll(items);
    for (final item in items) {
      final exists = _facilityOptions.any(
        (o) => o.toLowerCase() == item.toLowerCase(),
      );
      if (!exists) _facilityOptions.add(item);
    }
  }

  String? _normalizeRegionValue(String value, List<String> options) {
    if (value.isEmpty) return null;
    if (options.contains(value)) return value;
    final lower = value.toLowerCase();
    for (final o in options) {
      if (o.toLowerCase() == lower) return o;
    }
    return value;
  }

  // ---- Helpers ----
  String _messageFor(Object error) =>
      error is ApiException ? error.message : 'Terjadi kesalahan: $error';
  void _showSnackBar(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  bool _hasDocument(String type) {
    if (_existingDocumentTypes.contains(type)) return true;
    final label = _documentLabels[type];
    if (label != null && _existingDocumentTypes.contains(label)) return true;
    final key = _documentLabels.entries
        .where((e) => e.value == type)
        .map((e) => e.key)
        .cast<String?>()
        .firstWhere((_) => true, orElse: () => null);
    if (key != null && _existingDocumentTypes.contains(key)) return true;
    return false;
  }

  List<String> _facilitiesList() {
    final result = <String>[];
    final seen = <String>{};
    for (final f in _selectedFacilities) {
      final name = f.trim();
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      if (seen.add(key)) result.add(name);
    }
    return result;
  }

  bool get _isPerorangan => _entityType == 'Perorangan';
  String get _resolvedBusinessType {
    if (_isPerorangan) return 'Perorangan';
    return _businessTypeSelection == 'Lainnya'
        ? _businessTypeOther.text.trim()
        : _businessTypeSelection.trim();
  }

  String get _resolvedCompanyName =>
      _isPerorangan ? _applicantName.text.trim() : _companyName.text.trim();
  String get _resolvedCompanyAddress =>
      _isPerorangan ? _ownerAddress.text.trim() : _companyAddress.text.trim();
  String get _resolvedCompanyPhone =>
      _isPerorangan ? _applicantPhone.text.trim() : _companyPhone.text.trim();
  String get _resolvedOperatingHours => _operatingHoursSelection == 'Lainnya'
      ? _operatingHoursOther.text.trim()
      : _operatingHoursSelection.trim();

  // ---- Validation ----
  String? _validateStep(int step) {
    bool empty(TextEditingController c) => c.text.trim().isEmpty;
    switch (step) {
      case 0:
        if (empty(_applicantName)) return 'Nama pemohon wajib diisi.';
        if (empty(_applicantPhone)) {
          return 'Nomor HP/WhatsApp pemohon wajib diisi.';
        }
        if (empty(_ownerAddress)) return 'Alamat pemohon wajib diisi.';
        return null;
      case 1:
        if (_isPerorangan) {
          // Perorangan: tidak perlu isi data badan usaha/PT.
          if ((_selectedProvince ?? '').trim().isEmpty) {
            return 'Provinsi wajib dipilih.';
          }
          if ((_selectedCity ?? '').trim().isEmpty) {
            return 'Kota/kabupaten wajib dipilih.';
          }
          return null;
        }
        if (empty(_companyName)) return 'Nama perusahaan/usaha wajib diisi.';
        if (_resolvedBusinessType.isEmpty) {
          return _businessTypeSelection == 'Lainnya'
              ? 'Jenis badan usaha lainnya wajib diisi.'
              : 'Jenis badan usaha wajib dipilih.';
        }
        if (empty(_companyAddress)) return 'Alamat usaha wajib diisi.';
        if ((_selectedProvince ?? '').trim().isEmpty) {
          return 'Provinsi wajib dipilih.';
        }
        if ((_selectedCity ?? '').trim().isEmpty) {
          return 'Kota/kabupaten wajib dipilih.';
        }
        if (empty(_companyPhone)) return 'Nomor telepon usaha wajib diisi.';
        return null;
      case 2:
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
        return null;
      case 3:
        if (!_hasDocument('Identitas Pemohon') &&
            !_documents.containsKey('identity_document')) {
          return 'Lampirkan identitas pemohon.';
        }
        final ownershipDoc = _ownershipType == 'Sewa'
            ? 'lease_document'
            : 'ownership_document';
        final ownershipLabel = _ownershipType == 'Sewa'
            ? 'Perjanjian Sewa'
            : 'Bukti Kepemilikan';
        if (!_hasDocument(ownershipLabel) &&
            !_documents.containsKey(ownershipDoc)) {
          return 'Lampirkan $ownershipLabel.';
        }
        final needsAuth =
            _relationship == 'manager' || _relationship == 'representative';
        if (needsAuth &&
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
        return null;
      case 4:
        for (var i = 0; i < 4; i++) {
          final err = _validateStep(i);
          if (err != null) return err;
        }
        if (!_acceptedTerms) {
          return 'Kamu harus menyetujui pernyataan tanggung jawab.';
        }
        return null;
      default:
        return null;
    }
  }

  Future<void> _nextStep() async {
    final err = _validateStep(_currentStep);
    if (err != null) {
      _showSnackBar(err, Colors.red);
      return;
    }
    if (_currentStep < _steps.length - 1) {
      await _saveDraft();
      setState(() => _currentStep++);
      _pageController.animateToPage(
        _currentStep,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    } else {
      await _submit();
    }
  }

  Future<void> _prevStep() async {
    if (_currentStep > 0) {
      await _saveDraft();
      setState(() => _currentStep--);
      _pageController.animateToPage(
        _currentStep,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    } else {
      await _saveDraft();
      if (mounted) Navigator.maybePop(context);
    }
  }

  // ---- Submit ----
  Future<void> _submit() async {
    final validation = _validateStep(4);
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
        'entity_type': _entityType,
        // Perorangan: tidak isi data PT; kirim nilai turunan agar backend tetap valid.
        'company_name': _resolvedCompanyName,
        'business_type': _resolvedBusinessType,
        if (!_isPerorangan && _nib.text.trim().isNotEmpty)
          'nib': _nib.text.trim(),
        'company_address': _resolvedCompanyAddress,
        'city': (_selectedCity ?? '').trim(),
        'province': (_selectedProvince ?? '').trim(),
        'company_phone': _resolvedCompanyPhone,
        if (!_isPerorangan && _companyDescription.text.trim().isNotEmpty)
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
      );
      await VenueApplicationDraftService.clear(_userId);
      if (!mounted) return;
      _showSnackBar(
        'Pengajuan venue berhasil dikirim dan menunggu verifikasi Superadmin.',
        _green,
      );
      _clearDraft();
      await _load();
      if (mounted) {
        setState(
          () => _showForm = false,
        ); // tampilkan status menunggu, jangan langsung form
      }
    } catch (e) {
      if (mounted) _showSnackBar(_messageFor(e), Colors.red);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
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
    _acceptedTerms = false;
    _currentStep = 0;
    _sports.clear();
    _selectedFacilities.clear();
    _facilityOptions
      ..clear()
      ..addAll(_defaultFacilityOptions);
  }

  // ---- Build ----
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: Text('Pengajuan Pengelola Venue'),
        backgroundColor: context.appColors.surface,
        foregroundColor: _dark,
        elevation: 0,
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const SkeletonListPage(itemCount: 4, itemHeight: 100);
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

    // Seperti web: status pending/ditolak/disetujui/revisi ditampilkan dulu.
    // Form hanya dibuka lewat aksi eksplisit (ajukan/perbaiki/lanjut draft), bukan otomatis.
    if (_showForm && _canSubmit) return _buildFormFlow();
    if (_application != null) return _buildStatusView();
    // Belum pernah mengajukan.
    return _buildStartView();
  }

  Widget _buildStartView() {
    return ListView(
      padding: EdgeInsets.all(20),
      children: [
        Container(
          padding: EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: context.appColors.surface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: context.appColors.lightGreen,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.storefront_outlined,
                  color: _green,
                  size: 30,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Daftarkan Venue Anda',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: _dark,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Lengkapi data pemohon, data usaha, info venue, dan dokumen. Pengajuan akan diverifikasi Superadmin.',
                style: TextStyle(color: context.appColors.textSecondary, height: 1.5),
              ),
              const SizedBox(height: 18),
              _benefitRow(
                Icons.verified_outlined,
                'Pendaftaran gratis dan proses verifikasi jelas',
              ),
              _benefitRow(
                Icons.photo_library_outlined,
                'Cukup foto venue tampak depan & bagian dalam',
              ),
              _benefitRow(
                Icons.badge_outlined,
                'Perorangan bisa lanjut tanpa isi data PT',
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => setState(() => _showForm = true),
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    minimumSize: const Size(0, 50),
                  ),
                  icon: const Icon(Icons.edit_note_rounded),
                  label: const Text(
                    'Mulai Isi Pengajuan',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _benefitRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: _green),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: context.appColors.textSecondary, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormFlow() {
    return Column(
      children: [
        _buildProgressHeader(),
        Expanded(
          child: PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            onPageChanged: (i) => setState(() => _currentStep = i),
            children: [
              _stepScroll(_buildStepApplicant()),
              _stepScroll(_buildStepBusiness()),
              _stepScroll(_buildStepVenue()),
              _stepScroll(_buildStepDocuments()),
              _stepScroll(_buildStepReview()),
            ],
          ),
        ),
        _buildBottomBar(),
      ],
    );
  }

  Widget _stepScroll(List<Widget> children) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: children,
    );
  }

  Widget _buildProgressHeader() {
    return Container(
      color: context.appColors.surface,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Langkah ${_currentStep + 1} dari ${_steps.length}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: _dark,
                  ),
                ),
              ),
              if (_lastDraftSavedAt != null)
                Text(
                  'Draft tersimpan',
                  style: TextStyle(fontSize: 11, color: context.appColors.textSecondary),
                ),
            ],
          ),
          SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (_currentStep + 1) / _steps.length,
              minHeight: 8,
              backgroundColor: context.appColors.border,
              valueColor: const AlwaysStoppedAnimation<Color>(_green),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: List.generate(_steps.length, (i) {
              final active = i == _currentStep;
              final done = i < _currentStep;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: i == _steps.length - 1 ? 0 : 6,
                  ),
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: active || done
                              ? _green
                              : const Color(0xFFF3F4F6),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          done ? Icons.check_rounded : _steps[i].icon,
                          size: 16,
                          color: active || done
                              ? Colors.white
                              : context.appColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _steps[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: active ? _green : context.appColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final isLast = _currentStep == _steps.length - 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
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
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _isSubmitting ? null : _prevStep,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 50),
                side: BorderSide(color: context.appColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                _currentStep == 0 ? 'Simpan & Keluar' : 'Kembali',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _dark,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: _isSubmitting ? null : _nextStep,
              style: ElevatedButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _isSubmitting
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.appColors.surface,
                      ),
                    )
                  : Text(
                      isLast ? 'Kirim Pengajuan' : 'Lanjutkan',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Steps ----
  List<Widget> _buildStepApplicant() {
    return [
      _stepTitle('Data Pemohon', 'Isi identitas pemohon atau pengelola venue.'),
      _card(
        children: [
          _field(_applicantName, 'Nama Pemohon', required: true),
          _field(
            _applicantPhone,
            'Nomor HP/WhatsApp Pemohon',
            required: true,
            keyboardType: TextInputType.phone,
          ),
          _dropdown<String>(
            label: 'Hubungan dengan Usaha',
            value: _relationship,
            items: const {
              'owner': 'Pemilik',
              'manager': 'Pengelola',
              'representative': 'Perwakilan',
            },
            onChanged: (v) {
              setState(() => _relationship = v!);
              _scheduleDraftSave();
            },
          ),
          _field(_identityNumber, 'Nomor Identitas (opsional)'),
          _field(_ownerAddress, 'Alamat Pemohon', required: true, maxLines: 3),
        ],
      ),
    ];
  }

  List<Widget> _buildStepBusiness() {
    return [
      _stepTitle(
        'Data Usaha',
        'Pilih jenis usaha terlebih dahulu. Untuk perorangan, data usaha/PT tidak perlu diisi.',
      ),
      _card(
        children: [
          _dropdown<String>(
            label: 'Jenis Usaha',
            value: _entityType,
            items: const {
              'Perorangan': 'Perorangan',
              'Badan Usaha': 'Badan Usaha',
            },
            onChanged: (v) {
              setState(() => _entityType = v ?? _entityType);
              _scheduleDraftSave();
            },
          ),
          if (_isPerorangan)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.appColors.lightGreen,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFD7ECE0)),
              ),
              child: const Text(
                'Usaha perorangan: kamu bisa lanjut tanpa mengisi nama PT/badan usaha.',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF25613C),
                  height: 1.4,
                ),
              ),
            ),
          if (!_isPerorangan) ...[
            _field(_companyName, 'Nama Perusahaan / Usaha', required: true),
            _dropdown<String>(
              label: 'Jenis Badan Usaha',
              value: _businessTypeSelection,
              items: {for (final t in _businessTypeOptions) t: t},
              onChanged: (v) {
                setState(
                  () => _businessTypeSelection = v ?? _businessTypeSelection,
                );
                _scheduleDraftSave();
              },
            ),
            if (_businessTypeSelection == 'Lainnya')
              _field(
                _businessTypeOther,
                'Jenis Badan Usaha Lainnya',
                required: true,
              ),
            _field(_nib, 'NIB / Izin Usaha (opsional)'),
            _field(
              _companyAddress,
              'Alamat Usaha',
              required: true,
              maxLines: 3,
            ),
            _field(
              _companyPhone,
              'Telepon Usaha',
              required: true,
              keyboardType: TextInputType.phone,
            ),
            _field(
              _companyDescription,
              'Deskripsi Usaha (opsional)',
              maxLines: 3,
            ),
          ],
          _regionDropdown(
            label: 'Provinsi',
            value: _selectedProvince,
            options: indonesiaProvinces,
            onChanged: (v) {
              setState(() {
                _selectedProvince = v;
                final cities = citiesForProvince(_selectedProvince);
                if (_selectedCity != null && !cities.contains(_selectedCity)) {
                  _selectedCity = null;
                }
              });
              _scheduleDraftSave();
            },
          ),
          _regionDropdown(
            label: 'Kota/Kabupaten',
            value: _selectedCity,
            options: citiesForProvince(_selectedProvince),
            enabled: (_selectedProvince ?? '').isNotEmpty,
            hint: (_selectedProvince ?? '').isEmpty
                ? 'Pilih provinsi terlebih dahulu'
                : null,
            onChanged: (v) {
              setState(() => _selectedCity = v);
              _scheduleDraftSave();
            },
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildStepVenue() {
    return [
      _stepTitle('Data Venue', 'Detail venue yang akan diajukan.'),
      _card(
        children: [
          _field(_venueName, 'Nama Venue', required: true),
          _field(_address, 'Alamat Venue', required: true, maxLines: 3),
          _field(
            _contactPhone,
            'Nomor Kontak Venue',
            required: true,
            keyboardType: TextInputType.phone,
          ),
          _field(_description, 'Deskripsi Venue', required: true, maxLines: 4),
          const SizedBox(height: 4),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Cabang Olahraga *',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: _dark,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _addSportOption,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Tambah'),
                style: TextButton.styleFrom(foregroundColor: _green),
              ),
            ],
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
                checkmarkColor: _green,
                onSelected: (v) {
                  setState(() {
                    v ? _sports.add(sport) : _sports.remove(sport);
                  });
                  _scheduleDraftSave();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          _dropdown<String>(
            label: 'Status Kepemilikan',
            value: _ownershipType,
            items: const {'Milik Sendiri': 'Milik Sendiri', 'Sewa': 'Sewa'},
            onChanged: (v) {
              setState(() => _ownershipType = v!);
              _scheduleDraftSave();
            },
          ),
          _field(_googleMapsUrl, 'Google Maps URL (opsional)'),
          _dropdown<String>(
            label: 'Jam Operasional',
            value: _operatingHoursSelection,
            items: {for (final h in _operatingHoursOptions) h: h},
            onChanged: (v) {
              setState(
                () => _operatingHoursSelection = v ?? _operatingHoursSelection,
              );
              _scheduleDraftSave();
            },
          ),
          if (_operatingHoursSelection == 'Lainnya')
            _field(
              _operatingHoursOther,
              'Jam Operasional Lainnya',
              required: true,
              hint: 'Contoh: 07:00 - 23:00',
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _locationSearchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _searchInlineLocation(),
                  decoration: InputDecoration(
                    labelText: 'Cari Lokasi / Nama Tempat',
                    hintText: 'Contoh: GOR Senayan, Jl. Sudirman...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _locationSearchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () => setState(() {
                              _locationSearchCtrl.clear();
                              _locationResults = const [];
                              _locationSearchError = null;
                            }),
                          )
                        : null,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _searchingLocation ? null : _searchInlineLocation,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _searchingLocation
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Cari'),
              ),
            ],
          ),
          if (_locationSearchError != null) ...[
            const SizedBox(height: 6),
            Text(
              _locationSearchError!,
              style: const TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ],
          if (_locationResults.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: BoxDecoration(
                color: context.appColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.appColors.border),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _locationResults.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: context.appColors.border),
                itemBuilder: (ctx, i) {
                  final item = _locationResults[i];
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.place_outlined,
                      color: _green,
                      size: 20,
                    ),
                    title: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      item.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      setState(() {
                        _latitude.text = item.lat.toStringAsFixed(7);
                        _longitude.text = item.lon.toStringAsFixed(7);
                        if (_address.text.trim().isEmpty) {
                          _address.text = item.displayName;
                        }
                        _locationResults = const [];
                        _locationSearchError = null;
                      });
                      _scheduleDraftSave();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Koordinat diisi: ${item.name}'),
                          backgroundColor: _green,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _field(
                  _latitude,
                  'Latitude (opsional)',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  _longitude,
                  'Longitude (opsional)',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _openMapPicker,
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Pilih Lokasi di Peta'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _green,
                side: const BorderSide(color: _green),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Fasilitas',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: _dark,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _addFacilityOption,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Tambah'),
                style: TextButton.styleFrom(foregroundColor: _green),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Pilih fasilitas yang tersedia. Anda bisa menambah fasilitas lain.',
            style: TextStyle(fontSize: 11, color: _muted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _facilityOptions.map((facility) {
              final selected = _selectedFacilities.contains(facility);
              return FilterChip(
                label: Text(facility),
                selected: selected,
                selectedColor: const Color(0xFFE6F5EA),
                checkmarkColor: _green,
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      _selectedFacilities.add(facility);
                    } else {
                      _selectedFacilities.remove(facility);
                    }
                  });
                  _scheduleDraftSave();
                },
              );
            }).toList(),
          ),
        ],
      ),
    ];
  }

  Future<void> _addFacilityOption() async {
    var input = '';
    final added = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tambah Fasilitas'),
        content: TextField(
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'Contoh: Sound System',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => input = value,
          onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, input.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: _green,
              foregroundColor: Colors.white,
            ),
            child: const Text('Tambah'),
          ),
        ],
      ),
    );
    if (added == null || added.trim().isEmpty || !mounted) return;
    final name = added.trim();
    final exists = _facilityOptions.any(
      (o) => o.toLowerCase() == name.toLowerCase(),
    );
    setState(() {
      if (!exists) _facilityOptions.add(name);
      // pilih juga opsi yang sudah ada (case-insensitive)
      final canonical = _facilityOptions.firstWhere(
        (o) => o.toLowerCase() == name.toLowerCase(),
        orElse: () => name,
      );
      _selectedFacilities.add(canonical);
    });
    _scheduleDraftSave();
  }

  Future<void> _addSportOption() async {
    final available = _allowedSportOptions
        .where((s) => !_sportOptions.contains(s))
        .toList();
    if (available.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Untuk saat ini cabang olahraga yang tersedia hanya Futsal dan Badminton.',
          ),
        ),
      );
      return;
    }
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Tambah Cabang Olahraga'),
        children: available
            .map(
              (sport) => SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, sport),
                child: Text(sport),
              ),
            )
            .toList(),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _sportOptions.add(selected);
      _sports.add(selected);
    });
    _scheduleDraftSave();
  }

  Future<void> _searchInlineLocation() async {
    final query = _locationSearchCtrl.text.trim();
    if (query.length < 2) {
      setState(() {
        _locationSearchError = 'Masukkan minimal 2 karakter untuk mencari lokasi.';
        _locationResults = const [];
      });
      return;
    }
    setState(() {
      _searchingLocation = true;
      _locationSearchError = null;
    });
    try {
      final list = await VenueGeocodingService.instance.search(
        query: query,
        city: _selectedCity,
        province: _selectedProvince,
      );
      if (!mounted) return;
      setState(() {
        _searchingLocation = false;
        _locationResults = list;
        if (list.isEmpty) {
          _locationSearchError =
              'Lokasi tidak ditemukan. Coba kata kunci lain atau pilih di peta.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searchingLocation = false;
        _locationResults = const [];
        _locationSearchError = 'Gagal mencari lokasi. Periksa koneksi internet.';
      });
    }
  }

  Future<void> _openMapPicker() async {
    final lat = double.tryParse(_latitude.text.trim());
    final lng = double.tryParse(_longitude.text.trim());
    final hasInitial = lat != null && lng != null;
    final initialPoint = hasInitial
        ? LatLng(lat, lng)
        : const LatLng(-6.200000, 106.816666);

    final result = await showDialog<VenueLocationPickResult>(
      context: context,
      builder: (ctx) => VenueLocationPickerDialog(
        initialPoint: initialPoint,
        hasInitialCoordinates: hasInitial,
        city: _selectedCity,
        province: _selectedProvince,
      ),
    );

    if (result == null || !mounted) return;
    setState(() {
      _latitude.text = result.point.latitude.toStringAsFixed(7);
      _longitude.text = result.point.longitude.toStringAsFixed(7);
    });
    _scheduleDraftSave();
  }
  List<Widget> _buildStepDocuments() {
    final needsAuth =
        _relationship == 'manager' || _relationship == 'representative';
    return [
      _stepTitle(
        'Dokumen & Foto',
        'Unggah dokumen pendukung. Foto venue cukup tampak depan dan bagian dalam (seperti web).',
      ),
      _card(
        children: [
          _uploadTile(
            'identity_document',
            required: true,
            hint: 'Foto KTP/identitas pemohon yang jelas.',
          ),
          if (needsAuth)
            _uploadTile(
              'authorization_document',
              required: true,
              hint: 'Surat kuasa/penunjukan jika bukan pemilik langsung.',
            ),
          _uploadTile(
            _ownershipType == 'Sewa' ? 'lease_document' : 'ownership_document',
            required: true,
            hint: _ownershipType == 'Sewa'
                ? 'Perjanjian sewa venue.'
                : 'Bukti kepemilikan venue.',
          ),
          _uploadTile(
            'venue_exterior_photo',
            required: true,
            hint: 'Foto tampak depan venue.',
          ),
          _uploadTile(
            'venue_interior_photo',
            required: true,
            hint: 'Foto bagian dalam venue.',
          ),
          _uploadTile(
            'business_license',
            hint: 'Opsional. NIB/izin usaha jika ada.',
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildStepReview() {
    return [
      _stepTitle('Review & Kirim', 'Periksa kembali data sebelum dikirim.'),
      _reviewSection('Data Pemohon', [
        _reviewRow('Nama', _applicantName.text),
        _reviewRow('HP/WA', _applicantPhone.text),
        _reviewRow(
          'Hubungan',
          {
                'owner': 'Pemilik',
                'manager': 'Pengelola',
                'representative': 'Perwakilan',
              }[_relationship] ??
              _relationship,
        ),
        _reviewRow('Alamat', _ownerAddress.text),
      ]),
      _reviewSection('Data Usaha', [
        _reviewRow('Jenis Usaha', _entityType),
        if (!_isPerorangan) _reviewRow('Nama Usaha/PT', _companyName.text),
        if (!_isPerorangan) _reviewRow('Badan Usaha', _resolvedBusinessType),
        if (!_isPerorangan) _reviewRow('Alamat Usaha', _companyAddress.text),
        _reviewRow(
          'Wilayah',
          '${_selectedCity ?? '-'}, ${_selectedProvince ?? '-'}',
        ),
        if (!_isPerorangan) _reviewRow('Telepon Usaha', _companyPhone.text),
      ]),
      _reviewSection('Data Venue', [
        _reviewRow('Nama Venue', _venueName.text),
        _reviewRow('Alamat', _address.text),
        _reviewRow('Kontak', _contactPhone.text),
        _reviewRow('Olahraga', _sports.isEmpty ? '-' : _sports.join(', ')),
        _reviewRow('Kepemilikan', _ownershipType),
        _reviewRow('Jam Operasional', _resolvedOperatingHours),
      ]),
      _reviewSection('Dokumen & Foto', [
        _reviewRow('Dokumen terpilih', '${_documents.length} file baru'),
        _reviewRow('Dokumen server', '${_existingDocumentTypes.length} file'),
        _reviewRow('Foto venue', 'Tampak depan & bagian dalam'),
      ]),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.appColors.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: CheckboxListTile(
          value: _acceptedTerms,
          onChanged: (v) {
            setState(() => _acceptedTerms = v ?? false);
            _scheduleDraftSave();
          },
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: _green,
          title: const Text(
            'Saya bertanggung jawab atas kebenaran data dan dokumen yang diajukan.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
        ),
      ),
    ];
  }

  Widget _reviewSection(String title, List<Widget> rows) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: _dark,
            ),
          ),
          const SizedBox(height: 10),
          ...rows,
        ],
      ),
    );
  }

  Widget _reviewRow(String label, String value) {
    final v = value.trim().isEmpty ? '-' : value.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _dark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Upload / Photo ----
  Future<String?> _pickImage({bool useCamera = false}) async {
    try {
      final file = await _picker.pickImage(
        source: useCamera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      return file?.path;
    } catch (e) {
      if (mounted) _showSnackBar('Gagal memilih file: $e', Colors.red);
      return null;
    }
  }

  Future<void> _chooseDocument(String key) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.appColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Pilih dari galeri'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Ambil foto'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final path = await _pickImage(useCamera: choice == 'camera');
    if (path == null || !mounted) return;
    setState(() => _documents[key] = path);
    _scheduleDraftSave();
  }

  Widget _uploadTile(String key, {bool required = false, String? hint}) {
    final label = _documentLabels[key] ?? key;
    final picked = _documents[key];
    final exists = _hasDocument(label);
    final hasFile = picked != null || exists;
    return Container(
      margin: EdgeInsets.only(bottom: 14),
      width: double.infinity,
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: hasFile ? context.appColors.lightGreen : context.appColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasFile ? Color(0xFFB7E4C7) : context.appColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  required ? '$label *' : label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: _dark,
                  ),
                ),
              ),
              if (hasFile)
                const Icon(Icons.check_circle_rounded, color: _green, size: 18)
              else if (required)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: context.isDark
                        ? const Color(0xFF2B2110)
                        : const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Wajib',
                    style: TextStyle(
                      color: context.isDark
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFE65100),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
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
                : (hint ?? 'Unggah foto/scan jelas (JPG/PNG).'),
            style: TextStyle(
              fontSize: 12,
              color: context.appColors.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          if (picked != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(picked),
                height: 160,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  height: 120,
                  color: context.appColors.surfaceMuted,
                  alignment: Alignment.center,
                  child: const Icon(Icons.image_outlined, color: Colors.grey),
                ),
              ),
            )
          else
            InkWell(
              onTap: () => _chooseDocument(key),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 120,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: context.appColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Color(0xFFD1D5DB),
                    style: BorderStyle.solid,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: context.appColors.lightGreen,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.cloud_upload_outlined,
                        color: _green,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Ketuk untuk upload foto',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: _dark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Galeri atau kamera',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (picked != null)
                OutlinedButton.icon(
                  onPressed: () => _chooseDocument(key),
                  icon: const Icon(Icons.change_circle_outlined, size: 18),
                  label: const Text('Ganti'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _green,
                    side: const BorderSide(color: Color(0xFFB7E4C7)),
                  ),
                ),
              if (picked != null) const SizedBox(width: 8),
              if (picked != null)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _documents.remove(key));
                    _scheduleDraftSave();
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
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

  // ---- Status / Waiting ----
  Widget _buildStatusView() {
    final application = _application ?? const <String, dynamic>{};
    final status = application['status']?.toString() ?? 'pending';
    final note = application['admin_note']?.toString();
    final histories = application['histories'];
    final documents = application['documents'];
    final st = status.toLowerCase();
    final isPending = ['pending', 'menunggu'].contains(st);
    final isRejected = ['rejected', 'ditolak'].contains(st);
    final isRevision = ['revision', 'perlu revisi'].contains(st);
    final isApproved = ['approved', 'disetujui'].contains(st);
    final isDraft = ['draft'].contains(st);
    final canEdit =
        (_canSubmit || isRejected || isRevision || isDraft) &&
        !isPending &&
        !isApproved;

    return ArenaRefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.appColors.surface,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              children: [
                if (isPending)
                  _buildWaitingAnimation()
                else
                  _buildStatusIcon(status),
                const SizedBox(height: 20),
                Text(
                  _statusTitle(status),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: _dark,
                  ),
                ),
                const SizedBox(height: 8),
                _statusBadge(status),
                const SizedBox(height: 14),
                Text(
                  _statusMessage(status),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.appColors.textSecondary,
                    height: 1.5,
                    fontSize: 13,
                  ),
                ),
                if (application['venue_name'] != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    application['venue_name'].toString(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _dark,
                    ),
                  ),
                ],
                if (isApproved) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _openWebDashboard,
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text(
                        'Masuk ke Dashboard',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                    ),
                  ),
                ],
                if (note != null && note.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.isDark
                          ? const Color(0xFF2B2110)
                          : const Color(0xFFFFF4E5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Catatan Superadmin',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: context.appColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          note,
                          style: TextStyle(color: context.appColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
                if (isPending) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Status akan diperbarui setelah Superadmin memeriksa. Kamu tidak perlu mengisi ulang form sekarang.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.appColors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (documents is List && documents.isNotEmpty) ...[
            const SizedBox(height: 16),
            _sectionCard(
              'Dokumen Terunggah',
              documents
                  .whereType<Map>()
                  .map(
                    (d) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.description_outlined,
                        color: _green,
                      ),
                      title: Text(d['document_type']?.toString() ?? '-'),
                      subtitle: Text(d['original_name']?.toString() ?? ''),
                    ),
                  )
                  .toList(),
            ),
          ],
          if (histories is List && histories.isNotEmpty) ...[
            const SizedBox(height: 16),
            _sectionCard(
              'Riwayat Pengajuan',
              histories
                  .whereType<Map>()
                  .map(
                    (h) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history, color: _green),
                      title: Text(
                        '${_statusLabel(h['from_status']?.toString())} -> ${_statusLabel(h['to_status']?.toString())}',
                      ),
                      subtitle: Text(h['note']?.toString() ?? ''),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 18),
          if (canEdit)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  setState(() {
                    _showForm = true;
                    _currentStep = 0;
                  });
                },
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  minimumSize: const Size(0, 50),
                ),
                icon: Icon(
                  isRevision
                      ? Icons.edit_note_rounded
                      : (isDraft
                            ? Icons.play_arrow_rounded
                            : Icons.refresh_rounded),
                ),
                label: Text(
                  isRevision
                      ? 'Perbaiki Pengajuan'
                      : (isDraft ? 'Lanjutkan Draft' : 'Ajukan Ulang'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          if (canEdit) const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Muat Ulang Status'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              foregroundColor: _dark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaitingAnimation() {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, child) {
        final t = _pulseController.value;
        return SizedBox(
          width: 120,
          height: 120,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 120 - (t * 10),
                height: 120 - (t * 10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _green.withValues(alpha: 0.08 + (t * 0.06)),
                ),
              ),
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _green.withValues(alpha: 0.12),
                ),
                child: Icon(
                  Icons.hourglass_top_rounded,
                  color: _green,
                  size: 40,
                ),
              ),
              SizedBox(
                width: 110,
                height: 110,
                child: CircularProgressIndicator(
                  value: 0.25 + (t * 0.55),
                  strokeWidth: 5,
                  backgroundColor: context.appColors.lightGreen,
                  valueColor: const AlwaysStoppedAnimation<Color>(_green),
                  strokeCap: StrokeCap.round,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatusIcon(String status) {
    final s = status.toLowerCase();
    IconData icon = Icons.info_outline;
    Color color = Colors.blueGrey;
    if (s == 'approved') {
      icon = Icons.verified_rounded;
      color = _green;
    } else if (s == 'rejected') {
      icon = Icons.cancel_rounded;
      color = Colors.red;
    } else if (s == 'revision' || s == 'perlu revisi') {
      icon = Icons.edit_note_rounded;
      color = Colors.orange;
    }
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: color, size: 48),
    );
  }

  Widget _statusBadge(String status) {
    final label = _statusLabel(status);
    final color = switch (status.toLowerCase()) {
      'approved' => _green,
      'rejected' => Colors.red,
      'revision' || 'perlu revisi' => Colors.orange,
      _ => Colors.blueGrey,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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

  Future<void> _openWebDashboard() async {
    final uri = Uri.parse('https://arenasports.up.railway.app/login');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal membuka browser. Coba lagi.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal membuka halaman login dashboard.')),
      );
    }
  }

  String _statusTitle(String status) => switch (status.toLowerCase()) {
    'approved' => 'Pengajuan Disetujui',
    'rejected' => 'Pengajuan Ditolak',
    'revision' || 'perlu revisi' => 'Perlu Revisi',
    _ => 'Menunggu Persetujuan',
  };

  String _statusLabel(String? status) => switch (status?.toLowerCase()) {
    'pending' || 'menunggu' => 'Menunggu Verifikasi',
    'revision' || 'perlu revisi' => 'Perlu Revisi',
    'approved' => 'Disetujui',
    'rejected' => 'Ditolak',
    null || '' => '-',
    _ => status!,
  };

  String _statusMessage(String status) => switch (status.toLowerCase()) {
    'revision' || 'perlu revisi' =>
      'Pengajuan kamu perlu diperbaiki. Periksa catatan Superadmin lalu kirim ulang.',
    'approved' =>
      'Selamat! Pengajuan venue kamu disetujui. Silakan masuk kembali untuk mengakses menu pengelola venue.',
    'rejected' =>
      'Pengajuan venue kamu ditolak. Kamu masih dapat mengajukan ulang melalui aplikasi.',
    _ =>
      'Pengajuan kamu sedang ditinjau Superadmin. Kami akan memberi notifikasi saat status diperbarui.',
  };
  // ---- UI Helpers ----
  Widget _stepTitle(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: _dark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              color: context.appColors.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _sectionCard(String title, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: _dark,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _field(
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
          filled: true,
          fillColor: context.appColors.surfaceMuted,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _green, width: 1.5),
          ),
        ),
      ),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required Map<T, String> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        items: items.entries
            .map((e) => DropdownMenuItem<T>(value: e.key, child: Text(e.value)))
            .toList(),
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: '$label *',
          filled: true,
          fillColor: context.appColors.surfaceMuted,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _green, width: 1.5),
          ),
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
    final effectiveValue = (value != null && items.contains(value))
        ? value
        : null;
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
          filled: true,
          fillColor: context.appColors.surfaceMuted,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _green, width: 1.5),
          ),
        ),
      ),
    );
  }
}

class _StepDef {
  final String label;
  final IconData icon;
  const _StepDef(this.label, this.icon);
}

