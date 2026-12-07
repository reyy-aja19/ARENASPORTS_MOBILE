import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import '../models/match_model.dart';
import '../services/match_api.dart';
import '../services/session_service.dart';
import '../utils/currency_format.dart';
import '../widgets/app_network_image.dart';
import 'chat_screen.dart';

class MatchDetailScreen extends StatefulWidget {
  const MatchDetailScreen({super.key, required this.match});

  final MatchModel match;

  @override
  State<MatchDetailScreen> createState() => _MatchDetailScreenState();
}

class _MatchDetailScreenState extends State<MatchDetailScreen> {
  late MatchModel _match;
  bool _loading = false;
  bool _acting = false;
  bool _isGuest = true;
  Set<int> _joinedMatchIds = {};
  Set<int> _createdMatchIds = {};

  @override
  void initState() {
    super.initState();
    _match = widget.match;
    _loadSession();
    _refreshDetail();
  }

  Future<void> _loadSession() async {
    final guest = !await SessionService.isLoggedIn();
    if (!mounted) return;
    setState(() => _isGuest = guest);
  }

<<<<<<< HEAD
=======
  String? _mapEmbedUrl() {
    final fromApi = (_match.googleMapsEmbedUrl ?? '').trim();
    if (fromApi.isNotEmpty) return fromApi;

    final latitude = _match.venueLatitude;
    final longitude = _match.venueLongitude;
    if (latitude != null && longitude != null) {
      return 'https://www.google.com/maps?q=$latitude,$longitude&z=16&output=embed';
    }

    final address = _match.venueAddress.trim();
    if (address.isNotEmpty) {
      return 'https://www.google.com/maps?q=${Uri.encodeComponent(address)}&output=embed';
    }

    return null;
  }

  String _escapeHtml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
  }

  void _initMap() {
    final embed = _mapEmbedUrl();
    if (embed == null || embed.isEmpty) {
      _mapController = null;
      return;
    }

    // Google Maps menolak URL embed bila dimuat sebagai dokumen utama WebView
    // ("The Google Maps Embed API must be used in an iframe"). Bungkus peta
    // dalam iframe agar tetap bisa tampil di dalam WebView aplikasi.
    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
  <style>
    html, body { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; background: #eef4f1; }
    iframe { display: block; width: 100%; height: 100%; border: 0; }
  </style>
</head>
<body>
  <iframe src="${_escapeHtml(embed)}" loading="lazy" referrerpolicy="no-referrer-when-downgrade" allowfullscreen></iframe>
</body>
</html>
''';

    try {
      _mapController = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFFEEF4F1))
        ..loadHtmlString(html, baseUrl: '${ApiConfig.serverBaseUrl}/');
    } catch (_) {
      _mapController = null;
    }
  }
>>>>>>> origin/main

  Future<void> _refreshDetail() async {
    if (!_match.isOpenMatch) return;
    setState(() => _loading = true);
    try {
      final fresh = await MatchApi.matchDetail(_match.id);
      if (!mounted) return;
      setState(() {
        _match = fresh;
        _joinedMatchIds = fresh.joined ? {..._joinedMatchIds, fresh.id} : _joinedMatchIds;
        _createdMatchIds = fresh.isHost ? {..._createdMatchIds, fresh.id} : _createdMatchIds;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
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

  Future<void> _openExternal(String? url) async {
    final raw = (url ?? '').trim();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _handleJoin() async {
    if (_acting || _isGuest) return;
    final match = _match;
    if (match.isFull) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Maaf, peserta sudah penuh.'), backgroundColor: Colors.orange));
      return;
    }

    int? memberCount;
    String? teamName;
    if (match.isGroupMatch) {
      final teamController = TextEditingController();
      final memberController = TextEditingController(text: '1');
      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Gabung Cari Lawan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: teamController, decoration: const InputDecoration(labelText: 'Nama tim')),
              const SizedBox(height: 10),
              TextField(controller: memberController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah anggota')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gabung')),
          ],
        ),
      );
      teamName = teamController.text.trim();
      memberCount = int.tryParse(memberController.text.trim());
      teamController.dispose();
      memberController.dispose();
      if (result != true) return;
      if (teamName.isEmpty) return;
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Gabung Open Match'),
          content: const Text('Gabung sebagai pemain individu?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gabung')),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() => _acting = true);
    try {
      final result = await MatchApi.joinMatch(match.id, teamName: teamName, memberCount: memberCount);
      if (!mounted) return;
      if (result['success'] == true) {
        setState(() => _joinedMatchIds = {..._joinedMatchIds, match.id});
        await _refreshDetail();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result['message']?.toString() ?? 'Berhasil bergabung.'), backgroundColor: const Color(0xFF00A32A)));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result['message']?.toString() ?? 'Gagal bergabung.'), backgroundColor: Colors.orange));
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _handleEventRegister() async {
    if (_acting || _isGuest) return;
    final match = _match;
    final teamController = TextEditingController();
    final captainController = TextEditingController();
    final phoneController = TextEditingController();
    final membersController = TextEditingController(text: '1');
    final notesController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Daftar ${match.isTournament ? 'Turnamen' : 'Event'}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: teamController, decoration: const InputDecoration(labelText: 'Nama tim / peserta')),
              TextField(controller: captainController, decoration: const InputDecoration(labelText: 'Nama kapten / PIC')),
              TextField(controller: phoneController, decoration: const InputDecoration(labelText: 'No. WhatsApp')),
              TextField(controller: membersController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah anggota')),
              TextField(controller: notesController, decoration: const InputDecoration(labelText: 'Catatan')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Daftar')),
        ],
      ),
    );
    final team = teamController.text.trim();
    final captain = captainController.text.trim();
    final phone = phoneController.text.trim();
    final members = int.tryParse(membersController.text.trim()) ?? 1;
    final notes = notesController.text.trim();
    teamController.dispose();
    captainController.dispose();
    phoneController.dispose();
    membersController.dispose();
    notesController.dispose();
    if (ok != true) return;
    if (team.isEmpty || captain.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nama tim dan kapten wajib diisi.')));
      return;
    }

    setState(() => _acting = true);
    try {
      final result = await MatchApi.registerEvent(
        eventId: match.id,
        teamName: team,
        captainName: captain,
        captainPhone: phone,
        memberCount: members,
        notes: notes,
      );
      if (!mounted) return;
      final success = result['success'] == true;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result['message']?.toString() ?? (success ? 'Pendaftaran berhasil.' : 'Pendaftaran gagal.')),
        backgroundColor: success ? const Color(0xFF00A32A) : Colors.orange,
      ));
      final whatsappUrl = result['whatsapp_url']?.toString();
      if (success && whatsappUrl != null && whatsappUrl.isNotEmpty) {
        await _openExternal(whatsappUrl);
      }
      await _refreshDetail();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final match = _match;
    final started = _eventStarted(match);
    final ended = _eventEnded(match);
    final joined = match.joined || _joinedMatchIds.contains(match.id);
    final isHost = match.isHost || _createdMatchIds.contains(match.id);
    final showJoin = match.isOpenMatch && !isHost && !joined && !match.isFull && !started && !ended;
    final showRegister = match.isTournament && !match.isRegistered && !match.isFull && !started && !ended;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: Text(match.isTournament ? 'Detail Turnamen' : 'Detail Open Match', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1E2A2B))),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1E2A2B),
        elevation: 0,
        actions: [
          IconButton(onPressed: _loading ? null : _refreshDetail, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshDetail,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _heroCard(match, started, ended, joined),
            const SizedBox(height: 12),
            _sectionCard('Informasi Utama', Icons.info_outline_rounded, [
              _infoRow(Icons.calendar_month_outlined, 'Tanggal', match.tanggal),
              _infoRow(Icons.access_time_rounded, 'Waktu', '${match.startTime} - ${match.endTime}'),
              _infoRow(Icons.location_on_outlined, 'Venue', match.venueName.isNotEmpty ? match.venueName : '-'),
              _infoRow(Icons.stadium_outlined, 'Lapangan', match.fieldName.isNotEmpty ? match.fieldName : '-'),
              _infoRow(Icons.sports_soccer_outlined, 'Olahraga', match.jenis),
              _infoRow(Icons.group_outlined, 'Mode', match.modeLabel),
              _infoRow(Icons.person_outline, 'Penyelenggara', match.organizer),
              _infoRow(Icons.payments_outlined, 'Biaya', match.isTournament
                  ? (match.registrationFee == 0 ? 'GRATIS' : formatRupiah(match.registrationFee))
                  : (match.isFree ? 'GRATIS' : '${formatRupiah(match.biayaPerPemain ?? 0)} / ${match.capacityLabel}')),
              _infoRow(Icons.people_outline, 'Kapasitas', '${match.jumlahBergabung}/${match.jumlahPemain} ${match.capacityLabel}'),
              _infoRow(Icons.flag_outlined, 'Status', match.statusLabel.isNotEmpty ? match.statusLabel : match.status),
            ]),
            if (match.deskripsi.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              _sectionCard('Deskripsi', Icons.notes_rounded, [
                Text(match.deskripsi, style: TextStyle(fontSize: 13, height: 1.5, color: Colors.grey.shade800)),
              ]),
            ],
            const SizedBox(height: 12),
            _sectionCard(match.isTournament ? 'Pendaftar' : 'Peserta', Icons.groups_rounded, [
              if (match.isOpenMatch) ...[
                if (match.participants.isEmpty && match.registrations.isEmpty)
                  Text(match.isGroupMatch ? 'Belum ada tim lawan.' : 'Belum ada pemain bergabung.', style: TextStyle(color: Colors.grey.shade600, fontSize: 12))
                else ...[
                  ...match.registrations.map((r) => _personTile(
                        title: r.displayName,
                        subtitle: '${r.registrationType}${r.memberCount > 1 ? ' • ${r.memberCount} orang' : ''}${r.isMine ? ' • Kamu' : ''}',
                        icon: match.isGroupMatch ? Icons.shield_outlined : Icons.person_outline,
                      )),
                  if (match.registrations.isEmpty)
                    ...match.participants.map((p) => _personTile(
                          title: p.name,
                          subtitle: '${p.role}${p.isHost ? ' • Host' : ''}',
                          icon: Icons.person_outline,
                        )),
                ],
              ] else ...[
                if (match.registrations.isEmpty)
                  Text('Belum ada pendaftar.', style: TextStyle(color: Colors.grey.shade600, fontSize: 12))
                else
                  ...match.registrations.map((r) => _personTile(
                        title: r.displayName,
                        subtitle: '${r.status.isNotEmpty ? r.status : 'Terdaftar'}${r.memberCount > 1 ? ' • ${r.memberCount} orang' : ''}',
                        icon: Icons.emoji_events_outlined,
                      )),
              ],
            ]),
            if ((match.venueAddress).trim().isNotEmpty || (match.venueLatitude != null && match.venueLongitude != null) || (match.googleMapsUrl ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              _sectionCard('Lokasi', Icons.map_outlined, [
                if (match.venueAddress.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(match.venueAddress, style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.4)),
                  ),
                if (match.venueLatitude != null && match.venueLongitude != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
<<<<<<< HEAD
                      height: 220,
                      child: FlutterMap(
                        options: MapOptions(
                          initialCenter: LatLng(match.venueLatitude!, match.venueLongitude!),
                          initialZoom: 15,
                        ),
                        children: [
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.arenasports.mobile',
                          ),
                          MarkerLayer(markers: [
                            Marker(
                              point: LatLng(match.venueLatitude!, match.venueLongitude!),
                              width: 40,
                              height: 40,
                              child: const Icon(Icons.location_pin, color: Color(0xFF00A32A), size: 40),
                            ),
                          ]),
                          const RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
                        ],
=======
                      height: 260,
                      child: WebViewWidget(
                        controller: _mapController!,
                        // Biarkan WebView memenangkan gesture drag/pinch dari
                        // ListView induk agar peta bisa digeser dan di-zoom.
                        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                          Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
                        },
>>>>>>> origin/main
                      ),
                    ),
                  )
                else
                  Text('Peta tidak tersedia.', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                const SizedBox(height: 10),
                if ((match.googleMapsUrl ?? '').isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _openExternal(match.googleMapsUrl),
                    icon: const Icon(Icons.directions_outlined),
                    label: const Text('Buka Maps'),
                  ),
              ]),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x12000000), blurRadius: 10, offset: Offset(0, -2))]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showJoin)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _acting ? null : _handleJoin,
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00A32A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const Icon(Icons.group_add_outlined),
                    label: Text(_acting ? 'Memproses...' : 'Gabung Sekarang', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              if (showRegister)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _acting ? null : _handleEventRegister,
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00A32A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const Icon(Icons.app_registration_rounded),
                    label: Text(_acting ? 'Memproses...' : 'Daftar Sekarang', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              if (match.isOpenMatch && (joined || isHost)) ...[
                if (showJoin) const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(matchId: match.id, matchTitle: match.title))),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF00A32A), side: const BorderSide(color: Color(0xFF00A32A)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Masuk Grup Chat', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
              if (match.isTournament && (match.contactWhatsapp.isNotEmpty || match.contactPhone.isNotEmpty)) ...[
                if (showRegister) const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final phone = match.contactWhatsapp.isNotEmpty ? match.contactWhatsapp : match.contactPhone;
                      final normalized = phone.replaceAll(RegExp(r'[^0-9]'), '');
                      final wa = normalized.startsWith('0') ? '62${normalized.substring(1)}' : normalized;
                      _openExternal('https://wa.me/$wa');
                    },
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF128C7E), side: const BorderSide(color: Color(0xFF128C7E)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 18),
                    label: const Text('Hubungi Penyelenggara', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _heroCard(MatchModel match, bool started, bool ended, bool joined) {
    final statusColor = ended || started ? Colors.grey : (match.isFull ? Colors.orange : const Color(0xFF00A32A));
    final statusText = ended ? 'Selesai' : (started ? 'Berlangsung' : (match.isFull ? 'Penuh' : (match.statusLabel.isNotEmpty ? match.statusLabel : 'Open')));
    final total = match.jumlahPemain <= 0 ? 1 : match.jumlahPemain;
    final progress = (match.jumlahBergabung / total).clamp(0.0, 1.0);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7ECE9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: Stack(
              children: [
                AppNetworkImage(match.imageUrl, width: double.infinity, height: 190, fit: BoxFit.cover,
                  errorWidget: Container(height: 190, color: const Color(0xFFEAF7EE), child: const Center(child: Icon(Icons.sports_soccer, color: Color(0xFF00A32A), size: 48)))),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withOpacity(0.05), Colors.black.withOpacity(0.35)]),
                    ),
                  ),
                ),
                Positioned(
                  left: 12, top: 12,
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    _badge(match.isTournament ? 'TURNAMEN' : 'OPEN MATCH', match.isTournament ? const Color(0xFFF59E0B) : const Color(0xFF00A32A)),
                    _badge(statusText, statusColor),
                  ]),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                _badge(match.modeLabel, const Color(0xFF2563EB)),
                if (joined) _badge('Sudah Bergabung', const Color(0xFF0F766E)),
              ]),
              const SizedBox(height: 10),
              Text(match.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1E2A2B))),
              const SizedBox(height: 6),
              Text('${match.venueName} • ${match.fieldName}', style: TextStyle(color: Colors.grey.shade700, fontSize: 13)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: progress, minHeight: 8, backgroundColor: const Color(0xFFEAF2EC), color: const Color(0xFF00A32A)))),
                const SizedBox(width: 10),
                Text('${match.jumlahBergabung}/${match.jumlahPemain} ${match.capacityLabel}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
              ]),
              if (match.isTournament && match.prize.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFDE68A))),
                  child: Row(children: [
                    const Icon(Icons.emoji_events_rounded, color: Color(0xFFD97706)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Total Hadiah: ${match.prize}', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF92400E)))),
                  ]),
                ),
              ],
              if (_loading) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(minHeight: 2),
              ],
            ]),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(String title, IconData icon, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7ECE9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: const Color(0xFF00A32A)),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF1E2A2B))),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 10),
          SizedBox(width: 96, child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E2A2B)))),
        ],
      ),
    );
  }

  Widget _personTile({required String title, required String subtitle, required IconData icon}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFFF8FAF9), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(icon, size: 18, color: const Color(0xFF00A32A)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}
