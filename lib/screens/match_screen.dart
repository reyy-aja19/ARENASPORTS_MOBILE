import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/match_model.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../services/match_api.dart';
import '../services/session_service.dart';
import '../widgets/app_ui.dart';
import '../utils/auth_guard.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_network_image.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/scroll_fade_up.dart';
import '../theme/app_theme.dart';
import '../widgets/arena_refresh_indicator.dart';
import 'chat_screen.dart';
import 'create_match_screen.dart';
import 'match_detail_screen.dart';

class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key});

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  late Future<List<MatchModel>> futureMatches;
  bool _isGuest = true;
  bool _isCheckingSession = true;
  bool _isRefreshing = false;
  DateTime? _lastRefreshAt;
  Set<int> _joinedMatchIds = {};
  Set<int> _createdMatchIds = {};
  String _selectedEventType = 'open_match';
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedSport = 'Semua';
  String _statusFilter = 'all';
  String _typeFilter = 'all'; // all|santai|kompetitif
  String _dateFilter = 'all'; // all|today|week
  String _sortBy = 'nearest'; // nearest|latest
  List<MatchModel> _allMatches = const [];
  Position? _userPosition;
  Timer? _clockTimer;
  String? _feedError;

  @override
  void initState() {
    super.initState();
    futureMatches = _bootstrapFeed();
    _loadUserLocation();
    MatchApi.dataRevision.addListener(_onMatchDataChanged);
    SessionService.authRevision.addListener(_onSessionChanged);
    // Perbarui label waktu/status secara lokal tanpa memanggil API.
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadUserLocation() async {
    try {
      final pos = await LocationService.currentPosition();
      if (!mounted) return;
      setState(() => _userPosition = pos);
    } catch (_) {
      // Lokasi opsional; list tetap tampil tanpa urutan jarak.
    }
  }

  @override
  void dispose() {
    MatchApi.dataRevision.removeListener(_onMatchDataChanged);
    SessionService.authRevision.removeListener(_onSessionChanged);
    _clockTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onMatchDataChanged() {
    if (!mounted) return;
    _reloadMatchData(force: true);
  }

  void _onSessionChanged() {
    if (!mounted) return;
    _syncSessionAndReload();
  }

  Future<List<MatchModel>> _bootstrapFeed() async {
    final isGuest = !await SessionService.isLoggedIn();
    if (mounted) {
      setState(() {
        _isGuest = isGuest;
        _isCheckingSession = false;
      });
    }
    try {
      final matches = await _fetchMatches();
      return matches;
    } catch (e) {
      if (mounted) {
        setState(() => _feedError = _feedErrorMessage(e));
      }
      return const <MatchModel>[];
    }
  }

  String _feedErrorMessage(Object error) {
    if (error is ApiException) return error.message;
    return 'Gagal memuat event: $error';
  }

  Future<void> _retryFeed() async {
    if (!mounted) return;
    setState(() {
      _feedError = null;
      _isCheckingSession = true;
      futureMatches = _bootstrapFeed();
    });
  }

  Future<void> _syncSessionAndReload() async {
    final isGuest = !await SessionService.isLoggedIn();
    if (!mounted) return;

    setState(() {
      _isGuest = isGuest;
      _isCheckingSession = false;
    });
    await _reloadMatchData(force: true);
  }

  Future<List<MatchModel>> _fetchMatches() async {
    final feed = await MatchApi.fetchFeed();
    if (mounted) {
      setState(() {
        _allMatches = feed.matches;
        _joinedMatchIds = feed.matches
            .where((match) => match.joined)
            .map((match) => match.id)
            .toSet();
        _createdMatchIds = feed.matches
            .where((match) => match.isHost)
            .map((match) => match.id)
            .toSet();
      });
    }
    return feed.matches;
  }

  Future<void> _reloadMatchData({bool force = false}) async {
    if (_isRefreshing) return;
    final now = DateTime.now();
    final last = _lastRefreshAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _isRefreshing = true;
    _lastRefreshAt = now;
    try {
      final matches = await _fetchMatches();
      if (!mounted) return;
      setState(() {
        _feedError = null;
        futureMatches = Future.value(matches);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _feedError = _feedErrorMessage(e));
      }
    } finally {
      _isRefreshing = false;
    }
  }

  void _refreshData({bool force = false}) {
    _reloadMatchData(force: force);
  }

  DateTime? _eventDateTime(String date, String time) {
    final dateParts = date.split('-');
    if (dateParts.length != 3) return null;
    final year = int.tryParse(dateParts[0]);
    final month = int.tryParse(dateParts[1]);
    final day = int.tryParse(dateParts[2]);
    if (year == null || month == null || day == null) return null;

    final timeParts = time.split(':');
    final hour = int.tryParse(timeParts.first);
    final minute = timeParts.length > 1 ? int.tryParse(timeParts[1]) : 0;
    if (hour == null || minute == null) return null;

    return DateTime(year, month, day, hour, minute);
  }

  bool _eventEnded(MatchModel event) {
    final end = _eventDateTime(
      event.tanggal,
      event.endTime.isNotEmpty ? event.endTime : event.startTime,
    );
    return end != null && DateTime.now().isAfter(end);
  }

  List<String> _sportsFor(List<MatchModel> matches) {
    // Pilihan cabang olahraga dikunci hanya Futsal dan Badminton.
    return const <String>['Semua', 'Futsal', 'Badminton'];
  }

  int get _activeFilterCount {
    var count = 0;
    if (_selectedSport != 'Semua') count++;
    if (_statusFilter != 'all') count++;
    if (_selectedEventType == 'open_match' && _typeFilter != 'all') count++;
    if (_dateFilter != 'all') count++;
    if (_sortBy != 'nearest') count++;
    return count;
  }

  void _resetAllFilters() {
    setState(() {
      _selectedSport = 'Semua';
      _statusFilter = 'all';
      _typeFilter = 'all';
      _dateFilter = 'all';
      _sortBy = 'nearest';
    });
  }

  String? _whatsappUrlFor(MatchModel match) {
    final raw = match.contactWhatsapp.isNotEmpty
        ? match.contactWhatsapp
        : match.contactPhone;
    if (raw.trim().isEmpty) return null;
    var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '').trim();
    if (digits.startsWith('+')) digits = digits.substring(1);
    digits = digits.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    if (digits.startsWith('0')) {
      digits = '62${digits.substring(1)}';
    } else if (digits.startsWith('8')) {
      digits = '62$digits';
    }
    if (digits.length < 8) return null;
    return 'https://wa.me/$digits';
  }

  Future<void> _openFilterSheet() async {
    final isOpen = _selectedEventType == 'open_match';
    final sports = _sportsFor(_allMatches);
    String tempStatus = _statusFilter;
    String tempType = _typeFilter;
    String tempDate = _dateFilter;
    String tempSort = _sortBy;
    String tempSport = _selectedSport;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          Widget section(
            String title,
            List<MapEntry<String, String>> options,
            String current,
            void Function(String) onPick,
          ) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: context.appColors.textPrimary,
                  ),
                ),
                SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: options.map((o) {
                    final selected = current == o.key;
                    return ChoiceChip(
                      label: Text(o.value),
                      selected: selected,
                      onSelected: (_) => setModal(() => onPick(o.key)),
                      selectedColor: AppColors.primary,
                      showCheckmark: false,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : Color(0xFF475569),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      backgroundColor: context.appColors.surface,
                      side: BorderSide(
                        color: selected
                            ? AppColors.primary
                            : context.appColors.border,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
              ],
            );
          }

          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.84,
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  16 + MediaQuery.of(ctx).viewInsets.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: context.appColors.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    SizedBox(height: 14),
                    Text(
                      isOpen ? 'Filter Open Match' : 'Filter Event',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: context.appColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    section(
                      'Cabang Olahraga',
                      [
                        const MapEntry('Semua', 'Semua'),
                        ...sports
                            .where((s) => s != 'Semua')
                            .map((s) => MapEntry(s, s)),
                      ],
                      tempSport,
                      (v) => tempSport = v,
                    ),
                    section(
                      'Urutkan',
                      const [
                        MapEntry('nearest', 'Terdekat'),
                        MapEntry('latest', 'Waktu Terdekat'),
                      ],
                      tempSort,
                      (v) => tempSort = v,
                    ),
                    section(
                      'Tanggal',
                      const [
                        MapEntry('all', 'Semua'),
                        MapEntry('today', 'Hari Ini'),
                        MapEntry('week', '7 Hari'),
                      ],
                      tempDate,
                      (v) => tempDate = v,
                    ),
                    if (isOpen)
                      section(
                        'Status',
                        const [
                          MapEntry('all', 'Semua Status'),
                          MapEntry('mencari', 'Mencari Pemain'),
                          MapEntry('hampir_penuh', 'Hampir Penuh'),
                          MapEntry('penuh', 'Penuh'),
                          MapEntry('berlangsung', 'Berlangsung'),
                        ],
                        tempStatus,
                        (v) => tempStatus = v,
                      ),
                    if (isOpen)
                      section(
                        'Tipe Pertandingan',
                        const [
                          MapEntry('all', 'Semua'),
                          MapEntry('santai', 'Santai'),
                          MapEntry('kompetitif', 'Kompetitif'),
                        ],
                        tempType,
                        (v) => tempType = v,
                      ),
                    if (!isOpen)
                      section(
                        'Status Pendaftaran',
                        const [
                          MapEntry('all', 'Semua Status'),
                          MapEntry('dibuka', 'Dibuka'),
                          MapEntry('segera', 'Segera Dibuka'),
                          MapEntry('penuh', 'Penuh'),
                          MapEntry('selesai', 'Selesai'),
                          MapEntry('dibatalkan', 'Dibatalkan'),
                        ],
                        tempStatus,
                        (v) => tempStatus = v,
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              setModal(() {
                                tempStatus = 'all';
                                tempType = 'all';
                                tempDate = 'all';
                                tempSort = 'nearest';
                                tempSport = 'Semua';
                              });
                            },
                            child: const Text('Reset'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.primary,
                            ),
                            onPressed: () {
                              setState(() {
                                _statusFilter = tempStatus;
                                _typeFilter = tempType;
                                _dateFilter = tempDate;
                                _sortBy = tempSort;
                                _selectedSport = tempSport;
                              });
                              Navigator.pop(ctx);
                            },
                            child: const Text('Terapkan'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  double? _distanceKmFor(MatchModel match) {
    final pos = _userPosition;
    if (pos == null ||
        match.venueLatitude == null ||
        match.venueLongitude == null) {
      return null;
    }
    final meters = Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      match.venueLatitude!,
      match.venueLongitude!,
    );
    return meters / 1000.0;
  }

  List<MatchModel> _filteredEvents(List<MatchModel> matches) {
    final q = _searchQuery.trim().toLowerCase();
    final now = DateTime.now();
    final filtered = matches.where((match) {
      if (match.eventType != _selectedEventType) return false;
      if (match.eventType == 'open_match' && _eventEnded(match)) return false;
      if (_selectedSport != 'Semua' &&
          match.jenis.toLowerCase() != _selectedSport.toLowerCase()) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${match.title} ${match.venueName} ${match.fieldName} ${match.jenis} ${match.tanggal} ${match.venueAddress} ${match.organizer} ${match.registrationType}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }

      // date filter
      if (_dateFilter != 'all') {
        final dt = _eventDateTime(
          match.tanggal,
          match.startTime.isNotEmpty ? match.startTime : '00:00',
        );
        if (dt == null) return false;
        if (_dateFilter == 'today') {
          if (!(dt.year == now.year &&
              dt.month == now.month &&
              dt.day == now.day)) {
            return false;
          }
        } else if (_dateFilter == 'week') {
          final end = now.add(const Duration(days: 7));
          if (dt.isBefore(DateTime(now.year, now.month, now.day)) ||
              dt.isAfter(end)) {
            return false;
          }
        }
      }

      if (_selectedEventType == 'open_match') {
        final status = match.displayStatusAt(now);
        switch (_statusFilter) {
          case 'mencari':
            if (status != 'Mencari Pemain') return false;
            break;
          case 'hampir_penuh':
            if (status != 'Hampir Penuh') return false;
            break;
          case 'penuh':
            if (status != 'Penuh') return false;
            break;
          case 'berlangsung':
            if (status != 'Berlangsung') return false;
            break;
          default:
            break;
        }
        final mode = match.modeLabel.toLowerCase();
        if (_typeFilter == 'santai' &&
            !(mode.contains('santai') || mode.contains('fun'))) {
          return false;
        }
        if (_typeFilter == 'kompetitif' &&
            !(mode.contains('kompetitif') ||
                mode.contains('competitive') ||
                mode.contains('turnamen'))) {
          return false;
        }
      } else {
        final status = match.displayStatusAt(now).toLowerCase();
        switch (_statusFilter) {
          case 'dibuka':
            if (!status.contains('dibuka')) return false;
            break;
          case 'segera':
            if (!status.contains('segera')) return false;
            break;
          case 'penuh':
            if (!status.contains('penuh')) return false;
            break;
          case 'selesai':
            if (!status.contains('selesai')) return false;
            break;
          case 'dibatalkan':
            if (!status.contains('batal')) return false;
            break;
          default:
            break;
        }
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      if (_sortBy == 'nearest') {
        final da = _distanceKmFor(a);
        final db = _distanceKmFor(b);
        if (da != null && db != null) return da.compareTo(db);
        if (da != null) return -1;
        if (db != null) return 1;
      }
      final dta = _eventDateTime(
        a.tanggal,
        a.startTime.isNotEmpty ? a.startTime : '00:00',
      );
      final dtb = _eventDateTime(
        b.tanggal,
        b.startTime.isNotEmpty ? b.startTime : '00:00',
      );
      if (dta != null && dtb != null) return dta.compareTo(dtb);
      if (dta != null) return -1;
      if (dtb != null) return 1;
      return a.id.compareTo(b.id);
    });
    return filtered;
  }

  Widget _buildEventTabs() {
    final tabs = [
      ('open_match', 'Open Match', Icons.groups_rounded),
      ('tournament', 'Turnamen', Icons.emoji_events_rounded),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 0),
      child: Row(
        children: tabs.map((tab) {
          final selected = _selectedEventType == tab.$1;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: InkWell(
                onTap: () => setState(() {
                  _selectedEventType = tab.$1;
                  _selectedSport = 'Semua';
                  _statusFilter = 'all';
                  _typeFilter = 'all';
                  _dateFilter = 'all';
                }),
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primary : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        tab.$3,
                        size: 18,
                        color: selected
                            ? Colors.white
                            : context.appColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        tab.$2,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: selected
                              ? Colors.white
                              : context.appColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _openExternal(String? url) async {
    final raw = (url ?? '').trim();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _showMatchDetail(MatchModel matchArg) async {
    if (!await requireAuthenticatedUser(
      context,
      message: 'Login untuk melihat detail event dan bergabung.',
    )) {
      return;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MatchDetailScreen(match: matchArg)),
    );
    if (mounted) _refreshData(force: true);
  }

  Future<void> _handleJoinOrRegister(MatchModel match) async {
    if (!await requireAuthenticatedUser(
      context,
      message: match.isTournament
          ? 'Login untuk mendaftarkan tim ke turnamen ini.'
          : 'Login untuk bergabung ke Open Match ini.',
    )) {
      return;
    }
    if (!mounted) return;
    if (match.isTournament) {
      await _handleEventRegister(match);
    } else {
      await _handleJoin(match);
    }
  }

  Future<void> _handleEventRegister(MatchModel match) async {
    final teamCtrl = TextEditingController();
    final captainCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final memberCtrl = TextEditingController(text: '5');
    final notesCtrl = TextEditingController();
    bool agree = false;

    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: context.appColors.border,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Text(
                    'Daftar ${match.title}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Data tim disimpan, lalu kamu diarahkan ke WhatsApp penyelenggara.',
                    style: TextStyle(
                      color: context.appColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: teamCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Tim',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: captainCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Ketua Tim',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'WhatsApp Ketua',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: memberCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Jumlah Anggota',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: agree,
                    onChanged: (v) => setModal(() => agree = v ?? false),
                    title: const Text(
                      'Saya setuju data tim dibagikan ke penyelenggara dan lanjut konfirmasi via WhatsApp.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () {
                        if (teamCtrl.text.trim().isEmpty ||
                            captainCtrl.text.trim().isEmpty ||
                            phoneCtrl.text.trim().isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Nama tim, ketua, dan WhatsApp wajib diisi.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (!agree) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Setujui ketentuan pendaftaran terlebih dahulu.',
                              ),
                            ),
                          );
                          return;
                        }
                        Navigator.pop(ctx, true);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF168653),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Simpan & Lanjut WhatsApp'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (submitted != true || !mounted) return;
    showAppLoadingDialog(context, message: 'Mendaftarkan tim...');
    final result = await MatchApi.registerEvent(
      eventId: match.id,
      teamName: teamCtrl.text.trim(),
      captainName: captainCtrl.text.trim(),
      captainPhone: phoneCtrl.text.trim(),
      memberCount: int.tryParse(memberCtrl.text.trim()) ?? 1,
      notes: notesCtrl.text.trim(),
    );
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (!mounted) return;

    final ok = result['success'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message']?.toString() ?? ''),
        backgroundColor: ok ? Colors.green : Colors.red,
      ),
    );
    if (ok) {
      final wa = result['whatsapp_url']?.toString();
      if (wa != null && wa.isNotEmpty) {
        await _openExternal(wa);
      }
      _refreshData();
    }
  }

  Future<void> _handleJoin(MatchModel match) async {
    if (_joinedMatchIds.contains(match.id) || match.joined) return;

    String? teamName;
    int? memberCount;
    if (match.isGroupMatch) {
      final teamCtrl = TextEditingController();
      final memberCtrl = TextEditingController(text: '1');
      final submitted = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: context.appColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: context.appColors.border,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Text(
                'Gabung ${match.title}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Mode Cari Lawan: daftarkan tim/kelompok kamu.',
                style: TextStyle(
                  color: context.appColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: teamCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Tim/Kelompok',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: memberCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Jumlah Anggota',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () {
                    final name = teamCtrl.text.trim();
                    final count = int.tryParse(memberCtrl.text.trim()) ?? 0;
                    if (name.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Nama tim/kelompok wajib diisi.'),
                        ),
                      );
                      return;
                    }
                    if (count < 1) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Jumlah anggota tidak valid.'),
                        ),
                      );
                      return;
                    }
                    Navigator.pop(ctx, true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Gabung Tim'),
                ),
              ),
            ],
          ),
        ),
      );
      if (submitted != true || !mounted) return;
      teamName = teamCtrl.text.trim();
      memberCount = int.tryParse(memberCtrl.text.trim()) ?? 1;
    } else {
      final confirmed = await showAppConfirmDialog(
        context,
        title: 'Konfirmasi Join',
        message: 'Yakin ingin bergabung ke open match "${match.title}"?',
        icon: Icons.group_add_outlined,
        confirmLabel: 'Ya, Gabung',
      );
      if (!confirmed || !mounted) return;
    }

    ScaffoldMessenger.of(context).clearSnackBars();
    showAppLoadingDialog(context, message: 'Mendaftarkan kamu...');

    Map<String, dynamic> result;
    try {
      result = await MatchApi.joinMatch(
        match.id,
        teamName: teamName,
        memberCount: memberCount,
      );
    } catch (e) {
      result = {'success': false, 'message': 'Gagal bergabung: $e'};
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }

    if (!mounted) return;

    if (result['success'] == true) {
      setState(() => _joinedMatchIds = {..._joinedMatchIds, match.id});
      await _reloadMatchData(force: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Expanded(child: Text('Berhasil bergabung ke open match.')),
              TextButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatScreen(
                        matchId: match.id,
                        matchTitle: match.title,
                      ),
                    ),
                  );
                },
                child: Text(
                  'Masuk Grup Chat',
                  style: TextStyle(
                    color: context.appColors.surface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 5),
        ),
      );
    } else {
      final message =
          result['message']?.toString() ?? 'Gagal bergabung ke match.';
      final alreadyJoined = message.toLowerCase().contains('sudah bergabung');
      if (alreadyJoined) {
        setState(() => _joinedMatchIds = {..._joinedMatchIds, match.id});
        await _reloadMatchData(force: true);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: alreadyJoined ? Colors.orange : Colors.red,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final listBottomPadding = 118 + bottomInset;
    final activeFilters = _activeFilterCount;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: ArenaAppBar(
        title: 'Event',
        centerTitle: true,
        actions: [
          if (!_isGuest)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: () async {
                  final created = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CreateMatchScreen(),
                    ),
                  );
                  if (created == true && mounted) _refreshData(force: true);
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tambah'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
      body: _isCheckingSession
          ? const EventListSkeleton(itemCount: 3)
          : Column(
              children: [
                _buildEventTabs(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: TextField(
                            controller: _searchController,
                            onChanged: (v) => setState(() => _searchQuery = v),
                            decoration: InputDecoration(
                              hintText: 'Cari match, olahraga, venue, lokasi...',
                              prefixIcon: const Icon(
                                Icons.search,
                                color: AppColors.primary,
                              ),
                              suffixIcon: _searchQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Hapus pencarian',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 20,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                              filled: true,
                              fillColor: context.appColors.surface,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 14,
                                horizontal: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                  color: Color(0xFFE5E7EB),
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                  color: Color(0xFFE5E7EB),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: AppColors.primary,
                                  width: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      InkWell(
                        onTap: _openFilterSheet,
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: activeFilters > 0
                                    ? context.appColors.lightGreen
                                    : context.appColors.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: activeFilters > 0
                                      ? AppColors.primary
                                      : context.appColors.border,
                                ),
                              ),
                              child: const Icon(
                                Icons.tune_rounded,
                                color: AppColors.primary,
                              ),
                            ),
                            if (activeFilters > 0)
                              Positioned(
                                top: -6,
                                right: -6,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minWidth: 20,
                                    minHeight: 20,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '$activeFilters',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: FutureBuilder<List<MatchModel>>(
                    future: futureMatches,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const EventListSkeleton(itemCount: 3);
                      }
                      if (snapshot.hasError || _feedError != null) {
                        final message =
                            _feedError ??
                            _feedErrorMessage(snapshot.error ?? '');
                        return Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                size: 50,
                                color: Colors.red,
                              ),
                              const SizedBox(height: 10),
                              Text("Waduh! $message"),
                              TextButton(
                                onPressed: _retryFeed,
                                child: const Text("Coba Lagi"),
                              ),
                            ],
                          ),
                        );
                      }

                      final matches = _filteredEvents(snapshot.data ?? []);
                      if (matches.isEmpty) {
                        return ArenaRefreshIndicator(
                          onRefresh: () async => _refreshData(force: true),
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              20,
                              24,
                              20,
                              listBottomPadding,
                            ),
                            children: [_buildEmptyEventState()],
                          ),
                        );
                      }

                      return ArenaRefreshIndicator(
                        onRefresh: () async => _refreshData(force: true),
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            15,
                            4,
                            15,
                            listBottomPadding,
                          ),
                          itemCount: matches.length,
                          itemBuilder: (context, index) {
                            return ScrollFadeUp(child: _matchCard(matches[index]));
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildEmptyEventState() {
    final isOpenMatch = _selectedEventType == 'open_match';
    return Container(
      padding: EdgeInsets.fromLTRB(24, 32, 24, 28),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.appColors.border),
        boxShadow: AppShadows.subtle,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: context.appColors.lightGreen,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isOpenMatch
                  ? Icons.sports_soccer_rounded
                  : Icons.emoji_events_rounded,
              color: AppColors.primary,
              size: 46,
            ),
          ),
          SizedBox(height: 20),
          Text(
            isOpenMatch ? 'Main Bareng, Lebih Seru!' : 'Belum ada Turnamen',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: context.appColors.textPrimary,
            ),
          ),
          SizedBox(height: 10),
          Text(
            isOpenMatch
                ? 'Belum ada pertandingan terbuka saat ini. Ajak pemain lain dan temukan teman bermain baru.'
                : 'Turnamen dari admin akan muncul di sini. Tarik ke bawah untuk menyegarkan.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: context.appColors.textSecondary,
            ),
          ),
          if (_activeFilterCount > 0 || _searchQuery.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
                _resetAllFilters();
              },
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Reset Pencarian & Filter'),
            ),
          ],
          if (isOpenMatch && !_isGuest) ...[
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final created = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CreateMatchScreen(),
                    ),
                  );
                  if (created == true && mounted) _refreshData(force: true);
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Buat Open Match'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _matchCard(MatchModel match) {
    final now = DateTime.now();
    final displayStatus = match.displayStatusAt(now);
    final isFull = match.isFullByQuota;
    final isJoined =
        match.joined ||
        match.isRegistered ||
        _joinedMatchIds.contains(match.id);
    final isCreator = match.isHost || _createdMatchIds.contains(match.id);
    final isStarted = displayStatus == 'Berlangsung' || displayStatus == 'Selesai';
    final isEnded = displayStatus == 'Selesai' || displayStatus == 'Dibatalkan';
    final posterUrl = match.posterUrl;
    final waUrl = _whatsappUrlFor(match);
    final dateText = match.tanggal.length >= 10
        ? match.tanggal.substring(0, 10)
        : match.tanggal;
    final timeText = '${match.startTime} - ${match.endTime}';
    final locationText = match.fieldName.isNotEmpty
        ? match.fieldName
        : (match.venueName.isNotEmpty
              ? match.venueName
              : 'Lokasi belum ditentukan');
    final priceText = match.isTournament
        ? (match.registrationFee == 0
              ? 'Gratis'
              : 'Rp ${match.registrationFee}')
        : (match.isFree
              ? 'Gratis'
              : (match.biayaPerPemain == null
                    ? 'Biaya dibagi'
                    : 'Rp ${match.biayaPerPemain}/pemain'));
    final quotaText =
        '${match.jumlahBergabung}/${match.jumlahPemain} ${match.capacityLabel}';
    final regBadge = isCreator
        ? 'Penyelenggara'
        : (isJoined
              ? 'Sudah terdaftar'
              : (isEnded
                    ? displayStatus
                    : (isFull
                          ? 'Kuota penuh'
                          : (isStarted ? 'Berlangsung' : 'Terbuka'))));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F2D22).withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: const Color(0xFFEAF0EC)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _showMatchDetail(match),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (posterUrl != null)
                  Stack(
                    children: [
                      AppNetworkImage(
                        posterUrl,
                        width: double.infinity,
                        height: 144,
                        fit: BoxFit.cover,
                        fallbackIcon: Icons.sports_soccer_rounded,
                      ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.08),
                                Colors.black.withValues(alpha: 0.28),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        top: 12,
                        child: _eventTypeBadge(match.eventType),
                      ),
                      Positioned(
                        right: 12,
                        top: 12,
                        child: _registrationBadge(
                          regBadge,
                          isJoined: isJoined,
                          isCreator: isCreator,
                          isFull: isFull,
                        ),
                      ),
                    ],
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (posterUrl == null)
                        Row(
                          children: [
                            _eventTypeBadge(match.eventType),
                            const Spacer(),
                            _registrationBadge(
                              regBadge,
                              isJoined: isJoined,
                              isCreator: isCreator,
                              isFull: isFull,
                            ),
                          ],
                        ),
                      if (posterUrl == null)
                        const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  match.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    height: 1.25,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (match.isOpenMatch)
                                      _modeBadge(match.modeLabel),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          match.isTournament
                                              ? Icons.verified_user_outlined
                                              : Icons.person_outline,
                                          size: 14,
                                          color: Colors.blueGrey,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          match.organizer,
                                          style: const TextStyle(
                                            color: Colors.blueGrey,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          _buildStatusBadge(isFull, isStarted, match, displayStatus),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _eventInfoRow(
                        Icons.calendar_month_outlined,
                        '$dateText - $timeText',
                      ),
                      const SizedBox(height: 5),
                      _eventInfoRow(Icons.location_on_outlined, locationText),
                      const SizedBox(height: 5),
                      _eventInfoRow(Icons.payments_outlined, priceText),
                      const SizedBox(height: 5),
                      _eventInfoRow(Icons.groups_outlined, 'Kuota $quotaText'),
                      if (match.isTournament && match.prize.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        _eventInfoRow(Icons.emoji_events_outlined, match.prize),
                      ],
                      const Divider(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton.icon(
                          onPressed:
                              (isFull || isJoined || isCreator || isStarted)
                              ? null
                              : () => _handleJoinOrRegister(match),
                          icon: Icon(
                            isCreator
                                ? Icons.workspace_premium_rounded
                                : (isJoined
                                      ? Icons.check_circle_outline
                                      : (isStarted
                                            ? Icons.block_rounded
                                            : Icons.group_add_outlined)),
                            size: 18,
                          ),
                          label: Text(
                            isCreator
                                ? 'ANDA PEMBUAT MATCH'
                                : (isJoined
                                      ? (match.isTournament
                                            ? 'SUDAH TERDAFTAR'
                                            : 'SUDAH BERGABUNG')
                                      : (isStarted
                                            ? (match.isTournament
                                                  ? 'TURNAMEN SUDAH DIMULAI'
                                                  : 'MATCH SUDAH DIMULAI')
                                            : (isFull
                                                  ? (match.isTournament
                                                        ? 'KUOTA PENUH'
                                                        : 'MATCH PENUH')
                                                  : (match.isTournament
                                                        ? 'DAFTAR TURNAMEN'
                                                        : 'BERGABUNG DI MATCH')))),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: (isJoined || isCreator)
                                ? const Color(0xFF9E9E9E)
                                : context.appColors.border,
                            disabledForegroundColor: (isJoined || isCreator)
                                ? Colors.white
                                : context.appColors.textSecondary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            elevation: 0,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: (match.isOpenMatch && isCreator && !isEnded)
                            ? OutlinedButton.icon(
                                onPressed: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          CreateMatchScreen(match: match),
                                    ),
                                  );
                                  if (mounted) _refreshData(force: true);
                                },
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Text('Edit Open Match'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF168653),
                                  side: const BorderSide(
                                    color: Color(0xFF168653),
                                  ),
                                ),
                              )
                            : OutlinedButton.icon(
                                onPressed: () => _showMatchDetail(match),
                                icon: const Icon(Icons.info_outline, size: 18),
                                label: const Text('Detail & Lokasi'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF168653),
                                  side: const BorderSide(
                                    color: Color(0xFF168653),
                                  ),
                                ),
                              ),
                      ),
                      if (match.isTournament && waUrl != null) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () => _openExternal(waUrl),
                            icon: const FaIcon(
                              FontAwesomeIcons.whatsapp,
                              size: 18,
                            ),
                            label: const Text(
                              'HUBUNGI PENYELENGGARA',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF25D366),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (!match.isTournament) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                                onPressed: () {
                                  final canAccessChat =
                                      isJoined ||
                                      isCreator ||
                                      match.chatAvailable;
                                  if (!canAccessChat) {
                                    showAppInfoDialog(
                                      context,
                                      title: 'Belum Bergabung',
                                      message:
                                          'Gabung ke open match "${match.title}" dulu untuk masuk grup chat.',
                                      icon: Icons.lock_outline_rounded,
                                      accent: const Color(0xFFF59E0B),
                                    );
                                    return;
                                  }
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ChatScreen(
                                        matchId: match.id,
                                        matchTitle: match.title,
                                      ),
                                    ),
                                  );
                                },
                                icon: Icon(
                                  (isJoined || isCreator || match.chatAvailable)
                                      ? Icons.forum_outlined
                                      : Icons.lock_outline,
                                  size: 18,
                                ),
                                label: Text(
                                  (isJoined || isCreator || match.chatAvailable)
                                      ? 'MASUK GRUP CHAT'
                                      : 'MASUK GRUP CHAT (BERGABUNG DULU)',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                      (isJoined ||
                                          isCreator ||
                                          match.chatAvailable)
                                      ? Colors.blue.shade700
                                      : context.appColors.textSecondary,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _eventInfoRow(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: context.appColors.textSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF475569),
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }

  Widget _registrationBadge(
    String label, {
    required bool isJoined,
    required bool isCreator,
    required bool isFull,
  }) {
    final Color bg;
    final Color fg;
    if (isCreator) {
      bg = Color(0xFFE8F0FF);
      fg = Color(0xFF2563EB);
    } else if (isJoined) {
      bg = context.appColors.lightGreen;
      fg = AppColors.primary;
    } else if (isFull) {
      bg = const Color(0xFFFFF1F2);
      fg = const Color(0xFFDC2626);
    } else {
      bg = Colors.white;
      fg = const Color(0xFF0F766E);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _buildStatusBadge(
    bool isFull,
    bool isStarted,
    MatchModel match,
    String displayStatus,
  ) {
    final statusLabel = displayStatus.toUpperCase();
    Color color;
    switch (displayStatus) {
      case 'Selesai':
      case 'Dibatalkan':
        color = const Color(0xFF64748B);
        break;
      case 'Penuh':
        color = const Color(0xFFDC2626);
        break;
      case 'Hampir Penuh':
      case 'Berlangsung':
        color = const Color(0xFFD97706);
        break;
      case 'Segera Dibuka':
        color = const Color(0xFF2563EB);
        break;
      default:
        color = AppColors.primary;
    }
    final remaining = match.remainingSlotsCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '${match.jumlahBergabung}/${match.jumlahPemain}',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: color,
          ),
        ),
        Text(
          match.capacityLabel,
          style: TextStyle(
            fontSize: 10,
            color: context.appColors.textSecondary,
          ),
        ),
        Text(
          statusLabel,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        if (!isStarted && !isFull && remaining > 0)
          Text(
            'Sisa $remaining',
            style: TextStyle(
              fontSize: 10,
              color: context.appColors.textSecondary,
            ),
          ),
      ],
    );
  }

  Widget _eventTypeBadge(String eventType) {
    final isTournament = eventType == 'tournament';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isTournament ? const Color(0xFFFFF7D6) : const Color(0xFFE8F5EB),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isTournament ? 'TURNAMEN' : 'OPEN MATCH',
        style: TextStyle(
          color: isTournament ? Colors.amber.shade800 : AppColors.primary,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _modeBadge(String label) {
    final isCariLawan = label.toLowerCase().contains('lawan');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isCariLawan ? const Color(0xFFFFE8E8) : const Color(0xFFE8F0FF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: isCariLawan ? Colors.red.shade700 : Colors.blue.shade700,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}


