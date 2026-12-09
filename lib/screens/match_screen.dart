import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/match_model.dart';
import '../services/match_api.dart';
import '../services/session_service.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_network_image.dart';
import '../widgets/guest_access_overlay.dart';
import '../widgets/skeleton_loading.dart';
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
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    futureMatches = Future.value([]);
    _loadSession();
    MatchApi.dataRevision.addListener(_onMatchDataChanged);
    // Perbarui label waktu/status secara lokal tanpa memanggil API.
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !_isGuest) setState(() {});
    });
  }

  @override
  void dispose() {
    MatchApi.dataRevision.removeListener(_onMatchDataChanged);
    _clockTimer?.cancel();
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

  List<MatchModel> _filteredEvents(List<MatchModel> matches) {
    return matches.where((match) {
      if (match.eventType != _selectedEventType) return false;
      // Open Match hilang setelah waktu booking berakhir
      if (match.eventType == 'open_match' && _eventEnded(match)) return false;
      return true;
    }).toList();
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
                onTap: () => setState(() => _selectedEventType = tab.$1),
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
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: () async {
                  final created = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(builder: (_) => const CreateMatchScreen()),
                  );
                  if (created == true && mounted) _refreshData(force: true);
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tambah'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF00A32A),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
      body: _isCheckingSession
          ? const SkeletonListPage(itemCount: 5, itemHeight: 120)
          : GuestAccessOverlay(
              isGuest: _isGuest,
              message: 'Login untuk melihat dan bergabung ke Event.',
              child: Column(
                children: [
                  _buildEventTabs(),
                  Expanded(
                    child: FutureBuilder<List<MatchModel>>(
                      future: futureMatches,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const SkeletonListPage(
                            itemCount: 4,
                            itemHeight: 120,
                            hasHeader: false,
                          );
                        }

                        if (snapshot.hasError) {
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
                                Text("Waduh! ${snapshot.error}"),
                                TextButton(
                                  onPressed: () => _refreshData(force: true),
                                  child: const Text("Coba Lagi"),
                                ),
                              ],
                            ),
                          );
                        }

                        final matches = _filteredEvents(snapshot.data ?? []);
                        if (matches.isEmpty) {
                          return RefreshIndicator(
                            color: const Color(0xFF00A32A),
                            onRefresh: () async => _refreshData(force: true),
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
                              children: [
                                _buildEmptyEventState(),
                              ],
                            ),
                          );
                        }

                        return RefreshIndicator(
                          color: const Color(0xFF00A32A),
                          onRefresh: () async => _refreshData(force: true),
                          child: ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(15),
                            itemCount: matches.length,
                            itemBuilder: (context, index) {
                              return _matchCard(matches[index]);
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildEmptyEventState() {
    final isOpenMatch = _selectedEventType == 'open_match';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFEAF2EC)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F2D22).withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(color: Color(0xFFEAF7EE), shape: BoxShape.circle),
            child: Icon(
              isOpenMatch ? Icons.groups_rounded : Icons.emoji_events_rounded,
              color: const Color(0xFF00A32A),
              size: 44,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            isOpenMatch ? 'Belum ada Open Match' : 'Belum ada Turnamen',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF1E2A2B)),
          ),
          const SizedBox(height: 8),
          Text(
            isOpenMatch
                ? 'Buat open match dari booking yang sudah lunas atau tarik ke bawah untuk menyegarkan.'
                : 'Turnamen dari admin akan muncul di sini. Tarik ke bawah untuk menyegarkan.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, height: 1.5, color: Color(0xFF64748B)),
          ),
          if (isOpenMatch && !_isGuest) ...[
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final created = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(builder: (_) => const CreateMatchScreen()),
                  );
                  if (created == true && mounted) _refreshData(force: true);
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Buat Open Match'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00A32A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _matchCard(MatchModel match) {
    final isFull = match.jumlahBergabung >= match.jumlahPemain;
    final isJoined = match.joined || match.isRegistered || _joinedMatchIds.contains(match.id);
    final isCreator = match.isHost || _createdMatchIds.contains(match.id);
    final isStarted = _eventStarted(match);
    final dateText = match.tanggal.length >= 10 ? match.tanggal.substring(0, 10) : match.tanggal;
    final timeText = '${match.startTime} - ${match.endTime}';
    final locationText = match.fieldName.isNotEmpty
        ? match.fieldName
        : (match.venueName.isNotEmpty ? match.venueName : 'Lokasi belum ditentukan');
    final priceText = match.isTournament
        ? (match.registrationFee == 0 ? 'Gratis' : 'Rp ${match.registrationFee}')
        : (match.isFree ? 'Gratis' : (match.biayaPerPemain == null ? 'Biaya dibagi' : 'Rp ${match.biayaPerPemain}/pemain'));
    final quotaText = '${match.jumlahBergabung}/${match.jumlahPemain} ${match.capacityLabel}';
    final regBadge = isCreator ? 'Penyelenggara' : (isJoined ? 'Sudah terdaftar' : (isFull ? 'Kuota penuh' : 'Terbuka'));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F2D22).withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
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
                if ((match.imageUrl ?? '').isNotEmpty)
                  Stack(
                    children: [
                      AppNetworkImage(
                        match.imageUrl!,
                        width: double.infinity,
                        height: 150,
                        fit: BoxFit.cover,
                        fallbackIcon: Icons.sports_soccer_rounded,
                      ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.black.withValues(alpha: 0.08), Colors.black.withValues(alpha: 0.28)],
                            ),
                          ),
                        ),
                      ),
                      Positioned(left: 12, top: 12, child: _eventTypeBadge(match.eventType)),
                      Positioned(
                        right: 12,
                        top: 12,
                        child: _registrationBadge(regBadge, isJoined: isJoined, isCreator: isCreator, isFull: isFull),
                      ),
                    ],
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((match.imageUrl ?? '').isEmpty)
                        Row(
                          children: [
                            _eventTypeBadge(match.eventType),
                            const Spacer(),
                            _registrationBadge(regBadge, isJoined: isJoined, isCreator: isCreator, isFull: isFull),
                          ],
                        ),
                      if ((match.imageUrl ?? '').isEmpty) const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  match.title,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Color(0xFF1E293B)),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (match.isOpenMatch) _modeBadge(match.modeLabel),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          match.isTournament ? Icons.verified_user_outlined : Icons.person_outline,
                                          size: 14,
                                          color: Colors.blueGrey,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(match.organizer, style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          _buildStatusBadge(isFull, isStarted, match),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _eventInfoRow(Icons.calendar_month_outlined, '$dateText • $timeText'),
                      const SizedBox(height: 6),
                      _eventInfoRow(Icons.location_on_outlined, locationText),
                      const SizedBox(height: 6),
                      _eventInfoRow(Icons.payments_outlined, priceText),
                      const SizedBox(height: 6),
                      _eventInfoRow(Icons.groups_outlined, 'Kuota $quotaText'),
                      if (match.isTournament && match.prize.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _eventInfoRow(Icons.emoji_events_outlined, match.prize),
                      ],
                      const Divider(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: (isFull || isJoined || isCreator || isStarted)
                          ? null
                          : () => match.isTournament ? _handleEventRegister(match) : _handleJoin(match),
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
                                  ? (match.isTournament ? 'SUDAH TERDAFTAR' : 'SUDAH BERGABUNG')
                                  : (isStarted
                                        ? (match.isTournament ? 'TURNAMEN SUDAH DIMULAI' : 'MATCH SUDAH DIMULAI')
                                        : (isFull
                                              ? (match.isTournament ? 'KUOTA PENUH' : 'MATCH PENUH')
                                              : (match.isTournament ? 'DAFTAR TURNAMEN' : 'BERGABUNG DI MATCH')))),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00A32A),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: (isJoined || isCreator)
                            ? const Color(0xFF9E9E9E)
                            : Colors.grey.shade300,
                        disabledForegroundColor: (isJoined || isCreator)
                            ? Colors.white
                            : Colors.grey.shade600,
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
                    child: OutlinedButton.icon(
                      onPressed: () => _showMatchDetail(match),
                      icon: const Icon(Icons.info_outline, size: 18),
                      label: const Text('Detail & Lokasi'),
                      style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF168653), side: const BorderSide(color: Color(0xFF168653))),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: match.isTournament
                        ? ElevatedButton.icon(
                            onPressed: () async {
                              final waUrl = match.contactWhatsapp.isNotEmpty
                                  ? 'https://wa.me/${match.contactWhatsapp}'
                                  : '';
                              if (waUrl.isEmpty) {
                                showAppInfoDialog(
                                  context,
                                  title: 'WhatsApp Tidak Tersedia',
                                  message:
                                      'Nomor WhatsApp penyelenggara belum tersedia untuk turnamen ini.',
                                  icon: Icons.info_outline_rounded,
                                  accent: const Color(0xFFF59E0B),
                                );
                                return;
                              }
                              await _openExternal(waUrl);
                            },
                            icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 18),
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
                          )
                        : ElevatedButton.icon(
                            onPressed: () {
                              final canAccessChat = isJoined || isCreator || match.chatAvailable;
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
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  (isJoined || isCreator || match.chatAvailable)
                                      ? Colors.blue.shade700
                                      : Colors.grey.shade400,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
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
        ),
      ),
    );
  }


  Widget _eventInfoRow(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: const Color(0xFF64748B)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, color: Color(0xFF475569), height: 1.35),
          ),
        ),
      ],
    );
  }

  Widget _registrationBadge(String label, {required bool isJoined, required bool isCreator, required bool isFull}) {
    final Color bg;
    final Color fg;
    if (isCreator) {
      bg = const Color(0xFFE8F0FF);
      fg = const Color(0xFF2563EB);
    } else if (isJoined) {
      bg = const Color(0xFFEAF7EE);
      fg = const Color(0xFF00A32A);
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
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Text(label, style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w800)),
    );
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
