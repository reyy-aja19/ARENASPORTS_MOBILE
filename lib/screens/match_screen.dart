import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/match_model.dart';
import '../services/location_service.dart';
import '../services/match_api.dart';
import '../services/session_service.dart';
import '../utils/currency_format.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_network_image.dart';
import '../widgets/guest_access_overlay.dart';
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
  String _statusFilter = 'all'; // all|open|almost|full|closed
  String _typeFilter = 'all'; // all|santai|kompetitif / event status
  String _dateFilter = 'all'; // all|today|week
  String _sortBy = 'nearest'; // nearest|latest
  Position? _userPosition;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    futureMatches = Future.value([]);
    _loadSession();
    _loadUserLocation();
    MatchApi.dataRevision.addListener(_onMatchDataChanged);
    // Perbarui label waktu/status secara lokal tanpa memanggil API.
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !_isGuest) setState(() {});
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
    _clockTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onMatchDataChanged() {
    if (!mounted || _isGuest) return;
    _reloadMatchData();
  }

  Future<void> _loadSession() async {
    final isGuest = !await SessionService.isLoggedIn();

    if (!mounted) return;
    setState(() {
      _isGuest = isGuest;
      _isCheckingSession = false;
      if (!isGuest) futureMatches = _fetchMatches();
    });
  }

  Future<List<MatchModel>> _fetchMatches() async {
    final feed = await MatchApi.fetchFeed();
    if (mounted) {
      setState(() {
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
    if (_isGuest || _isRefreshing) return;
    final now = DateTime.now();
    final last = _lastRefreshAt;
    if (!force && last != null && now.difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _isRefreshing = true;
    _lastRefreshAt = now;
    try {
      final matches = await _fetchMatches();
      if (!mounted) return;
      setState(() {
        futureMatches = Future.value(matches);
      });
    } catch (_) {
      // Keep current UI state on transient refresh errors.
    } finally {
      _isRefreshing = false;
    }
  }

  void _refreshData({bool force = false}) {
    if (_isGuest) return;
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

  bool _eventStarted(MatchModel event) {
    final start = _eventDateTime(event.tanggal, event.startTime);
    return start != null && !DateTime.now().isBefore(start);
  }

  bool _eventEnded(MatchModel event) {
    final end = _eventDateTime(event.tanggal, event.endTime.isNotEmpty ? event.endTime : event.startTime);
    return end != null && DateTime.now().isAfter(end);
  }

  Future<void> _openFilterSheet() async {
    String tempStatus = _statusFilter;
    String tempType = _typeFilter;
    String tempDate = _dateFilter;
    String tempSort = _sortBy;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setModal) {
        Widget section(String title, List<MapEntry<String,String>> options, String current, void Function(String) onPick) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF1E2A2B))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: options.map((o) {
              final selected = current == o.key;
              return ChoiceChip(label: Text(o.value), selected: selected, onSelected: (_) => setModal(() => onPick(o.key)),
                selectedColor: const Color(0xFF00A32A), showCheckmark: false,
                labelStyle: TextStyle(color: selected ? Colors.white : const Color(0xFF475569), fontSize: 12, fontWeight: FontWeight.w600),
                backgroundColor: Colors.white, side: BorderSide(color: selected ? const Color(0xFF00A32A) : const Color(0xFFE2E8F0)));
            }).toList()),
            const SizedBox(height: 14),
          ]);
        }

        final isOpen = _selectedEventType == 'open_match';
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(999)))),
            const SizedBox(height: 14),
            const Text('Filter', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF1E2A2B))),
            const SizedBox(height: 14),
            section('Urutkan', const [MapEntry('nearest','Terdekat'), MapEntry('latest','Waktu Terdekat')], tempSort, (v)=> tempSort=v),
            section('Tanggal', const [MapEntry('all','Semua'), MapEntry('today','Hari Ini'), MapEntry('week','7 Hari')], tempDate, (v)=> tempDate=v),
            if (isOpen) section('Status', const [MapEntry('all','Semua'), MapEntry('open','Mencari Pemain'), MapEntry('almost','Hampir Penuh'), MapEntry('full','Penuh'), MapEntry('closed','Sudah Dimulai')], tempStatus, (v)=> tempStatus=v),
            if (isOpen) section('Tipe Pertandingan', const [MapEntry('all','Semua'), MapEntry('santai','Santai'), MapEntry('kompetitif','Kompetitif')], tempType, (v)=> tempType=v),
            if (!isOpen) section('Status Pendaftaran', const [MapEntry('all','Semua'), MapEntry('open','Buka'), MapEntry('closed','Tutup/Selesai')], tempStatus, (v)=> tempStatus=v),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: (){ setModal((){ tempStatus='all'; tempType='all'; tempDate='all'; }); }, child: const Text('Reset'))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00A32A)), onPressed: (){ setState((){ _statusFilter=tempStatus; _typeFilter=tempType; _dateFilter=tempDate; _sortBy=tempSort; }); Navigator.pop(ctx); }, child: const Text('Terapkan'))),
            ]),
          ]),
        );
      }),
    );
  }

  double? _distanceKmFor(MatchModel match) {
    final pos = _userPosition;
    if (pos == null || match.venueLatitude == null || match.venueLongitude == null) return null;
    final meters = Geolocator.distanceBetween(pos.latitude, pos.longitude, match.venueLatitude!, match.venueLongitude!);
    return meters / 1000.0;
  }

  List<MatchModel> _filteredEvents(List<MatchModel> matches) {
    final q = _searchQuery.trim().toLowerCase();
    final now = DateTime.now();
    final filtered = matches.where((match) {
      if (match.eventType != _selectedEventType) return false;
      if (match.eventType == 'open_match' && _eventEnded(match)) return false;
      if (_selectedSport != 'Semua' && match.jenis.toLowerCase() != _selectedSport.toLowerCase()) return false;
      if (q.isNotEmpty) {
        final hay = '${match.title} ${match.venueName} ${match.fieldName} ${match.jenis} ${match.tanggal} ${match.venueAddress}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }

      // date filter
      if (_dateFilter != 'all') {
        final dt = _eventDateTime(match.tanggal, match.startTime.isNotEmpty ? match.startTime : '00:00');
        if (dt == null) return false;
        if (_dateFilter == 'today') {
          if (!(dt.year == now.year && dt.month == now.month && dt.day == now.day)) return false;
        } else if (_dateFilter == 'week') {
          final end = now.add(const Duration(days: 7));
          if (dt.isBefore(DateTime(now.year, now.month, now.day)) || dt.isAfter(end)) return false;
        }
      }

      if (_selectedEventType == 'open_match') {
        final full = match.jumlahBergabung >= match.jumlahPemain;
        final started = _eventStarted(match);
        final remaining = (match.jumlahPemain - match.jumlahBergabung).clamp(0, 999);
        final almost = !full && !started && remaining <= 2 && match.jumlahPemain > 0;
        if (_statusFilter == 'open' && (full || started)) return false;
        if (_statusFilter == 'almost' && !almost) return false;
        if (_statusFilter == 'full' && !full) return false;
        if (_statusFilter == 'closed' && !started && !full) return false;
        final mode = match.modeLabel.toLowerCase();
        if (_typeFilter == 'santai' && !(mode.contains('santai') || mode.contains('fun'))) return false;
        if (_typeFilter == 'kompetitif' && !(mode.contains('kompetitif') || mode.contains('competitive') || mode.contains('turnamen'))) return false;
      } else {
        // event filters
        final status = match.statusLabel.toLowerCase();
        if (_statusFilter == 'open' && !(status.contains('buka') || status.contains('open') || status.contains('aktif'))) return false;
        if (_statusFilter == 'closed' && !(status.contains('tutup') || status.contains('selesai') || status.contains('closed'))) return false;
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
      final dta = _eventDateTime(a.tanggal, a.startTime.isNotEmpty ? a.startTime : '00:00');
      final dtb = _eventDateTime(b.tanggal, b.startTime.isNotEmpty ? b.startTime : '00:00');
      if (dta != null && dtb != null) return dta.compareTo(dtb);
      if (dta != null) return -1;
      if (dtb != null) return 1;
      return a.id.compareTo(b.id);
    });
    return filtered;
  }

  List<String> _sportOptions(List<MatchModel> matches) {
    // Filter cabang olahraga dibatasi sesuai kebutuhan saat ini.
    return const ['Semua', 'Futsal', 'Badminton'];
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
                onTap: () => setState(() { _selectedEventType = tab.$1; _selectedSport = 'Semua'; _statusFilter='all'; _typeFilter='all'; _dateFilter='all'; }),
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: selected ? const Color(0xFF00A32A) : Colors.white,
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
                        color: selected ? Colors.white : Colors.grey.shade600,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        tab.$2,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: selected ? Colors.white : Colors.grey.shade700,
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
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MatchDetailScreen(match: matchArg)),
    );
    if (mounted) _refreshData(force: true);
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setModal) {
        return Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 42, height: 4, margin: const EdgeInsets.only(bottom: 14), decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(99)))),
              Text('Daftar ${match.title}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text('Data tim disimpan, lalu kamu diarahkan ke WhatsApp penyelenggara.', style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
              const SizedBox(height: 14),
              TextField(controller: teamCtrl, decoration: const InputDecoration(labelText: 'Nama Tim', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: captainCtrl, decoration: const InputDecoration(labelText: 'Nama Ketua Tim', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp Ketua', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: memberCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah Anggota', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: notesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Catatan (opsional)', border: OutlineInputBorder())),
              CheckboxListTile(contentPadding: EdgeInsets.zero, value: agree, onChanged: (v) => setModal(() => agree = v ?? false),
                title: const Text('Saya setuju data tim dibagikan ke penyelenggara dan lanjut konfirmasi via WhatsApp.', style: TextStyle(fontSize: 12))),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, height: 48, child: ElevatedButton(
                onPressed: () {
                  if (teamCtrl.text.trim().isEmpty || captainCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nama tim, ketua, dan WhatsApp wajib diisi.')));
                    return;
                  }
                  if (!agree) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Setujui ketentuan pendaftaran terlebih dahulu.')));
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF168653), foregroundColor: Colors.white),
                child: const Text('Simpan & Lanjut WhatsApp'),
              )),
            ]),
          ),
        );
      }),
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result['message']?.toString() ?? ''), backgroundColor: ok ? Colors.green : Colors.red));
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
        backgroundColor: Colors.white,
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
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Text(
                'Gabung ${match.title}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                'Mode Cari Lawan: daftarkan tim/kelompok kamu.',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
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
                        const SnackBar(content: Text('Nama tim/kelompok wajib diisi.')),
                      );
                      return;
                    }
                    if (count < 1) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Jumlah anggota tidak valid.')),
                      );
                      return;
                    }
                    Navigator.pop(ctx, true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00A32A),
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
                child: const Text(
                  'Masuk Grup Chat',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 5),
        ),
      );
    } else {
      final message = result['message']?.toString() ?? 'Gagal bergabung ke match.';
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
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text(
          "Event",
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        actions: [
          if (!_isGuest)
            TextButton.icon(
              onPressed: () async {
                final created = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => const CreateMatchScreen()),
                );
                if (created == true && mounted) _refreshData(force: true);
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Tambah'),
              style: TextButton.styleFrom(foregroundColor: const Color(0xFF00A32A)),
            ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Color(0xFF00A32A)),
            onPressed: _isGuest ? null : () => _refreshData(force: true),
          ),
        ],
      ),
      body: _isCheckingSession
          ? const Center(child: CircularProgressIndicator())
          : GuestAccessOverlay(
              isGuest: _isGuest,
              message: 'Login untuk melihat dan bergabung ke Event.',
              child: Column(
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
                                hintText: 'Cari nama, venue, atau lokasi...',
                                prefixIcon: const Icon(Icons.search, color: Color(0xFF00A32A)),
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF00A32A), width: 1.2)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        InkWell(
                          onTap: _openFilterSheet,
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFE5E7EB)),
                            ),
                            child: const Icon(Icons.tune_rounded, color: Color(0xFF00A32A)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: FutureBuilder<List<MatchModel>>(
                      future: futureMatches,
                      builder: (context, snapshot) {
                        final allMatches = snapshot.data ?? const <MatchModel>[];
                        final sportOptions = _sportOptions(allMatches);
                        if (!sportOptions.contains(_selectedSport)) {
                          // keep state sane without setState during build
                        }
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator(color: Color(0xFF00A32A)));
                        }
                        if (snapshot.hasError) {
                          return Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.error_outline, size: 50, color: Colors.red),
                                const SizedBox(height: 10),
                                Text("Waduh! ${snapshot.error}"),
                                TextButton(onPressed: () => _refreshData(force: true), child: const Text("Coba Lagi")),
                              ],
                            ),
                          );
                        }

                        final matches = _filteredEvents(allMatches);
                        return Column(
                          children: [
                            SizedBox(
                              height: 40,
                              child: ListView.separated(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                scrollDirection: Axis.horizontal,
                                itemCount: sportOptions.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 8),
                                itemBuilder: (context, i) {
                                  final sport = sportOptions[i];
                                  final selected = _selectedSport == sport;
                                  return ChoiceChip(
                                    label: Text(sport),
                                    selected: selected,
                                    onSelected: (_) => setState(() => _selectedSport = sport),
                                    selectedColor: const Color(0xFF00A32A),
                                    labelStyle: TextStyle(color: selected ? Colors.white : const Color(0xFF334155), fontWeight: FontWeight.w600, fontSize: 12),
                                    backgroundColor: Colors.white,
                                    side: BorderSide(color: selected ? const Color(0xFF00A32A) : const Color(0xFFE5E7EB)),
                                    showCheckmark: false,
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: matches.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 72, height: 72,
                                              decoration: BoxDecoration(color: const Color(0xFFEAF7EE), borderRadius: BorderRadius.circular(20)),
                                              child: Icon(_selectedEventType == 'open_match' ? Icons.sports_soccer_rounded : Icons.emoji_events_outlined, color: const Color(0xFF00A32A), size: 36),
                                            ),
                                            const SizedBox(height: 14),
                                            Text(_selectedEventType == 'open_match' ? 'Belum Ada Pertandingan' : 'Belum Ada Event', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF1E2A2B))),
                                            const SizedBox(height: 6),
                                            Text(
                                              _selectedEventType == 'open_match'
                                                  ? 'Jadilah yang pertama membuat pertandingan dan ajak teman bermain.'
                                                  : 'Belum ada event olahraga yang tersedia saat ini. Nantikan event menarik berikutnya.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(fontSize: 13, color: Colors.grey.shade600, height: 1.4),
                                            ),
                                            if (_selectedEventType == 'open_match' && !_isGuest) ...[
                                              const SizedBox(height: 14),
                                              FilledButton.icon(
                                                onPressed: () async {
                                                  final created = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const CreateMatchScreen()));
                                                  if (created == true && mounted) _refreshData(force: true);
                                                },
                                                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00A32A)),
                                                icon: const Icon(Icons.add_rounded),
                                                label: const Text('Buat Open Match'),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    )
                                  : RefreshIndicator(
                                      onRefresh: () async => _refreshData(force: true),
                                      child: ListView.builder(
                                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                                        itemCount: matches.length,
                                        itemBuilder: (context, index) => _matchCard(matches[index]),
                                      ),
                                    ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _matchCard(MatchModel match) {
    final isFull = match.jumlahBergabung >= match.jumlahPemain;
    final isJoined = match.joined || match.isRegistered || _joinedMatchIds.contains(match.id);
    final isCreator = match.isHost || _createdMatchIds.contains(match.id);
    final isStarted = _eventStarted(match);
    final remaining = (match.jumlahPemain - match.jumlahBergabung).clamp(0, 999);
    final almostFull = !isFull && !isStarted && remaining <= 2 && match.jumlahPemain > 0;
    final statusText = match.isTournament
        ? (match.statusLabel.isNotEmpty ? match.statusLabel : (isFull ? 'Penuh' : 'Pendaftaran Dibuka'))
        : (isStarted ? 'Sudah Dimulai' : (isFull ? 'Penuh' : (almostFull ? 'Hampir Penuh' : 'Mencari Pemain')));
    final statusColor = (isFull || isStarted)
        ? const Color(0xFF64748B)
        : (almostFull ? const Color(0xFFF59E0B) : const Color(0xFF00A32A));
    final canChat = match.isOpenMatch && (isCreator || isJoined);
    final progress = match.jumlahPemain <= 0 ? 0.0 : (match.jumlahBergabung / match.jumlahPemain).clamp(0.0, 1.0);
    final image = match.imageUrl;
    final dateText = match.tanggal.length >= 10 ? match.tanggal.substring(0, 10) : match.tanggal;
    final timeText = '${match.startTime} - ${match.endTime}';
    final distanceKm = _distanceKmFor(match);
    final distanceText = distanceKm == null ? null : (distanceKm < 1 ? '${(distanceKm * 1000).round()} m' : '${distanceKm.toStringAsFixed(1)} km');

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFECEFF3)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _showMatchDetail(match),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Stack(children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: AppNetworkImage(
                    image,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorWidget: Container(
                      color: const Color(0xFFEAF7EE),
                      child: Center(child: Icon(match.isTournament ? Icons.emoji_events_rounded : Icons.sports_soccer_rounded, size: 44, color: const Color(0xFF00A32A))),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withOpacity(0.02), Colors.black.withOpacity(0.18)]))),
                ),
                Positioned(top: 10, left: 10, right: 10, child: Wrap(spacing: 6, runSpacing: 6, children: [
                  _overlayBadge(statusText, statusColor),
                  if (match.isOpenMatch) _overlayBadge(match.modeLabel, const Color(0xFF0F766E)),
                  _overlayBadge(match.jenis, Colors.white.withOpacity(0.92), textColor: const Color(0xFF1E2A2B)),
                ])),
              ]),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(match.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1E2A2B), height: 1.25)),
                  const SizedBox(height: 8),
                                    _iconLine(Icons.location_on_outlined, match.venueName.isNotEmpty ? '${match.venueName}${match.venueAddress.isNotEmpty ? ' • ${match.venueAddress}' : ''}${distanceText != null ? ' • $distanceText' : ''}' : 'Lokasi belum tersedia'),
                  const SizedBox(height: 6),
                  _iconLine(Icons.calendar_today_outlined, dateText),
                  const SizedBox(height: 6),
                  _iconLine(Icons.access_time_rounded, timeText),
                  const SizedBox(height: 10),
                  if (match.isOpenMatch) ...[
                    Row(children: [
                      const Icon(Icons.groups_outlined, size: 15, color: Color(0xFF64748B)),
                      const SizedBox(width: 6),
                      Text('${match.jumlahBergabung}/${match.jumlahPemain} pemain', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                      const Spacer(),
                      Text(isFull ? 'Penuh' : '$remaining slot lagi', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: isFull ? Colors.grey.shade600 : const Color(0xFF00A32A))),
                    ]),
                    const SizedBox(height: 8),
                    ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: progress, minHeight: 7, backgroundColor: const Color(0xFFEAF2EC), color: const Color(0xFF00A32A))),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text(match.isFree ? 'Gratis / Patungan' : formatRupiah(match.biayaPerPemain ?? 0), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF00A32A)))),
                      Flexible(child: Text(match.organizer, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: Colors.grey.shade600))),
                    ]),
                  ] else ...[
                    _iconLine(Icons.emoji_events_outlined, match.prize.isNotEmpty ? match.prize : 'Event olahraga'),
                    const SizedBox(height: 6),
                    _iconLine(Icons.payments_outlined, match.registrationFee == 0 ? 'Gratis' : 'Biaya pendaftaran ${formatRupiah(match.registrationFee)}'),
                    const SizedBox(height: 6),
                    _iconLine(Icons.person_outline, 'Penyelenggara: ${match.organizer}'),
                  ],
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: SizedBox(
                        height: 42,
                        child: ElevatedButton(
                          onPressed: () => _showMatchDetail(match),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00A32A), foregroundColor: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                          child: const Text('Lihat Detail', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                    if (canChat) ...[
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 42,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(matchId: match.id, matchTitle: match.title)));
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF00A32A),
                            side: const BorderSide(color: Color(0xFF00A32A)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(Icons.forum_rounded, size: 18),
                          label: const Text('Chat', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _overlayBadge(String text, Color bg, {Color textColor = Colors.white}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(color: textColor, fontSize: 10.5, fontWeight: FontWeight.w700)),
    );
  }

  Widget _iconLine(IconData icon, String text) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 15, color: const Color(0xFF64748B)),
      const SizedBox(width: 6),
      Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0xFF475569), height: 1.3))),
    ]);
  }

  Widget _buildStatusBadge(bool isFull, bool isStarted, MatchModel match) {
    final statusLabel = isStarted ? 'MULAI' : (isFull ? 'PENUH' : (match.statusLabel.isNotEmpty ? match.statusLabel.toUpperCase() : 'OPEN'));
    final color = isStarted || isFull ? Colors.orange : const Color(0xFF00A32A);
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
          style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
        ),
        Text(
          statusLabel,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: color,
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
          color: isTournament ? Colors.amber.shade800 : const Color(0xFF00A32A),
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
