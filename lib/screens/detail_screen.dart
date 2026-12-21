import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import '../models/field_model.dart';
import '../models/promo_model.dart';
import '../models/review_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../utils/currency_format.dart';
import '../widgets/app_network_image.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/facility_badge.dart';
import '../widgets/photo_gallery_screen.dart';
import 'court_detail_screen.dart';
import 'promo_detail_screen.dart';
import 'promo_list_screen.dart';

class DetailScreen extends StatefulWidget {
  final FieldModel field;

  const DetailScreen({super.key, required this.field});

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  late final PageController _pageController;
  late FieldModel _field;
  int _currentPage = 0;
  bool _isLoading = true;
  String? _error;
  List<PromoModel> _promos = const [];
  final Map<int, String> _courtAvailabilityStatus = {};

  @override
  void initState() {
    super.initState();
    _field = widget.field;
    _pageController = PageController();
    _loadDetail();
  }



  String _normalizeAvailabilityLabel(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return 'Tersedia';
    final low = s.toLowerCase();
    if (low == 'tersedia' || low == 'beroperasi') return 'Tersedia';
    if (low == 'penuh') return 'Penuh';
    if (low == 'tutup' || low.contains('tutup')) return 'Tutup';
    if (low == 'perbaikan') return 'Perbaikan';
    if (low == 'perawatan') return 'Perawatan';
    if (low == 'maintenance') return 'Maintenance';
    return s;
  }
  DateTime _nowWib() => DateTime.now().toUtc().add(const Duration(hours: 7));

  int _toMinutes(String time) {
    final parts = time.split(':');
    final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return hour * 60 + minute;
  }

  bool _isPastSlotWib(String startTime, DateTime nowWib) {
    final slotMinutes = _toMinutes(startTime);
    final nowMinutes = nowWib.hour * 60 + nowWib.minute;
    // Jam sudah lewat / sedang berjalan dianggap lewat (WIB).
    return slotMinutes <= nowMinutes;
  }

  Future<void> _loadCourtAvailability(List<CourtModel> courts) async {
    final nowWib = _nowWib();
    final dateStr =
        '${nowWib.year}-${nowWib.month.toString().padLeft(2, '0')}-${nowWib.day.toString().padLeft(2, '0')}';

    // Seed dari payload backend (sudah mempertimbangkan WIB/jam operasional).
    for (final court in courts) {
      _courtAvailabilityStatus[court.id] = _normalizeAvailabilityLabel(court.availabilityStatus);
    }
    if (mounted) setState(() {});

    await Future.wait(courts.map((court) async {
      final base = _normalizeAvailabilityLabel(court.availabilityStatus);
      // Status final non-slot (tutup/perbaikan/perawatan) jangan dioverride jadi Penuh.
      if (const {'Tutup', 'Perbaikan', 'Perawatan', 'Maintenance'}.contains(base)) {
        return;
      }
      try {
        final availability = await ApiService.instance.availability(court.id, dateStr);
        final slots = availability.slots;
        final nowMinutes = nowWib.hour * 60 + nowWib.minute;
        final openMinutes = _toMinutes(availability.opening);
        var closeMinutes = _toMinutes(availability.closing);
        if (closeMinutes <= openMinutes) {
          closeMinutes = closeMinutes == 0 ? 24 * 60 : closeMinutes + (24 * 60);
        }
        final isPastClose = nowMinutes >= closeMinutes;

        final hasAvailable = slots.any((s) => s.available && !_isPastSlotWib(s.startTime, nowWib));
        final hasBookedFuture = slots.any((s) => !s.available && !_isPastSlotWib(s.startTime, nowWib));
        final hasPassed = slots.any((s) => _isPastSlotWib(s.startTime, nowWib));

        final String status;
        if (hasAvailable) {
          status = 'Tersedia';
        } else if (hasBookedFuture) {
          // Slot masa depan memang terbooking semua.
          status = 'Penuh';
        } else if (hasPassed || isPastClose || slots.isEmpty) {
          // Semua slot hari ini sudah lewat / jam operasional sudah selesai.
          status = 'Tutup';
        } else {
          status = 'Penuh';
        }

        if (!mounted) return;
        setState(() {
          _courtAvailabilityStatus[court.id] = status;
        });
      } catch (_) {
        // Fallback ke status dari API payload.
      }
    }));
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final detail = await ApiService.instance.venueDetail(widget.field.id);
      if (!mounted) return;
      setState(() {
        _field = detail.venue;
        _promos = detail.promos;
        _isLoading = false;
      });
      // Hitung status ketersediaan nyata (hari ini WIB) untuk tiap lapangan.
      _loadCourtAvailability(detail.venue.courts);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.message;
      });
    }
  }

  List<String> get galleryImages => _field.allImages;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  String? _mapsUrl() {
    final googleUrl = (_field.googleMapsUrl ?? '').trim();
    if (googleUrl.isNotEmpty) return googleUrl;
    final lat = _field.latitude;
    final lng = _field.longitude;
    if (lat != null && lng != null) {
      return 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
    }
    final address = (_field.address ?? '').trim();
    if (address.isNotEmpty) {
      return 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address)}';
    }
    return null;
  }

  Future<void> _openExternal(String? url) async {
    final raw = (url ?? '').trim();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: DetailPageSkeleton(),
      );
    }

    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 46, color: Colors.red),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
              TextButton.icon(
                onPressed: _loadDetail,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba Lagi'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('Kembali'),
              ),
            ],
          ),
        ),
      );
    }

    final images = galleryImages;
    final activeImageCount = images.isEmpty ? 1 : images.length;
    final courts = _field.courts;
    final courtNumbers = courts.isNotEmpty
        ? List.generate(courts.length, (index) => index + 1)
        : List.generate(_field.courtCount, (index) => index + 1);
    final firstRowCount = (courtNumbers.length + 1) ~/ 2;
    final secondRow = courtNumbers.length > firstRowCount
        ? courtNumbers.sublist(firstRowCount)
        : <int>[];

    final isOpenNow = _field.isOpenNow;
    final venueStatusLabel = _field.liveOperationalLabel?.trim().isNotEmpty == true
        ? _field.liveOperationalLabel!.trim()
        : (isOpenNow ? 'Buka Sekarang' : 'Tutup (Di Luar Jam Operasional)');

    return Scaffold(
      backgroundColor: context.appColors.background,
      body: SafeArea(
        child: ArenaRefreshIndicator(
          onRefresh: _loadDetail,
          child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Foto Tampilan Depan Venue & Slider
              Stack(
                children: [
                  SizedBox(
                    height: 240,
                    width: double.infinity,
                    child: images.isEmpty
                        ? Container(
                            color: Colors.blueGrey[200],
                            child: Icon(
                              _field.type.toLowerCase().contains('badminton')
                                  ? Icons.sports_tennis
                                  : Icons.sports_soccer,
                              size: 50,
                              color: Colors.white70,
                            ),
                          )
                        : PageView.builder(
                            controller: _pageController,
                            itemCount: images.length,
                            onPageChanged: (index) {
                              setState(() => _currentPage = index);
                            },
                            itemBuilder: (context, index) => GestureDetector(
                              onTap: () => _openGallery(images, index),
                              child: AppNetworkImage(
                                images[index],
                                fit: BoxFit.cover,
                                backgroundColor: Colors.blueGrey[200],
                                fallbackIcon: Icons.image,
                                fallbackIconColor: Colors.white70,
                              ),
                            ),
                          ),
                  ),
                  Positioned(
                    top: 12,
                    left: 15,
                    child: CircleAvatar(
                      backgroundColor: context.appColors.surface,
                      child: BackButton(color: context.appColors.textPrimary),
                    ),
                  ),
                  // Badge Status Operasional (real-time WIB)
                  Positioned(
                    top: 16,
                    right: 15,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isOpenNow ? AppColors.primary : Colors.orange.shade700,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2))
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isOpenNow ? Icons.check_circle_outline : Icons.pause_circle_outline,
                            size: 13,
                            color: context.appColors.surface,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            venueStatusLabel,
                            style: TextStyle(
                              color: context.appColors.surface,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (images.length > 1)
                    Positioned(
                      bottom: 10,
                      right: 15,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${_currentPage + 1}/$activeImageCount',
                          style: TextStyle(
                            color: context.appColors.surface,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  if (images.isNotEmpty)
                    Positioned(
                      bottom: 10,
                      left: 15,
                      child: Material(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          onTap: () => _openGallery(images, _currentPage),
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.photo_library_outlined,
                                  color: context.appColors.surface,
                                  size: 14,
                                ),
                                SizedBox(width: 5),
                                Text(
                                  'Lihat galeri',
                                  style: TextStyle(
                                    color: context.appColors.surface,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),

              Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 2. Nama Venue
                    Text(
                      _field.name,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: context.appColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 6),

                    // 3. Jenis Olahraga & Jumlah Lapangan
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ...(_field.sports.isNotEmpty ? _field.sports : [_field.type])
                            .where((s) => s.trim().isNotEmpty)
                            .map(
                              (sport) => _infoPill(
                                icon: sport.toLowerCase().contains('badminton')
                                    ? Icons.sports_tennis
                                    : Icons.sports_soccer,
                                label: sport,
                                background: context.appColors.lightGreen,
                                foreground: Color(0xFF166534),
                              ),
                            ),
                        _infoPill(
                          icon: Icons.stadium_outlined,
                          label: '${_field.courtCount} Lapangan',
                          background: Color(0xFFF1F5F9),
                          foreground: Color(0xFF334155),
                        ),
                        _infoPill(
                          icon: isOpenNow ? Icons.check_circle_outline : Icons.pause_circle_outline,
                          label: venueStatusLabel,
                          background: isOpenNow ? context.appColors.lightGreen : const Color(0xFFFFF7ED),
                          foreground: isOpenNow ? const Color(0xFF166534) : const Color(0xFF9A3412),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Informasi Pengelola (Dikelola oleh)
                    Row(
                      children: [
                        const Icon(
                          Icons.person_outline,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Dikelola oleh: ${_field.displayManager}',
                            style: TextStyle(
                              color: Colors.grey.shade800,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),

                    // Informasi Perusahaan (Opsional, hanya jika tersedia)
                    if (_field.companyName != null &&
                        _field.companyName!.isNotEmpty &&
                        _field.companyName != _field.name) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.business_outlined,
                            size: 16,
                            color: Colors.grey,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Badan Usaha: ${_field.companyName!}',
                              style: TextStyle(
                                color: context.appColors.textSecondary,
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Alamat Venue
                    if (_field.address != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.location_on_outlined,
                              size: 16,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _field.address!,
                              style: TextStyle(
                                color: context.appColors.textSecondary,
                                fontSize: 12,
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_field.latitude != null && _field.longitude != null) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          height: 180,
                          child: Stack(
                            children: [
                              FlutterMap(
                                options: MapOptions(
                                  initialCenter: LatLng(_field.latitude!, _field.longitude!),
                                  initialZoom: 15,
                                ),
                                children: [
                                  TileLayer(
                                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                    userAgentPackageName: 'com.example.penyewaan_lapangan',
                                  ),
                                  MarkerLayer(
                                    markers: [
                                      Marker(
                                        point: LatLng(_field.latitude!, _field.longitude!),
                                        width: 40,
                                        height: 40,
                                        child: const Icon(Icons.location_pin, color: AppColors.primary, size: 40),
                                      ),
                                    ],
                                  ),
                                  const RichAttributionWidget(
                                    attributions: [TextSourceAttribution('OpenStreetMap contributors')],
                                  ),
                                ],
                              ),
                            ],
                          ),
                          ),
                        ),
                    ],
                    if (_mapsUrl() != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _openExternal(_mapsUrl()),
                        icon: const Icon(Icons.directions_outlined),
                        label: const Text('Buka Maps'),
                      ),
                    ],

                    // Jam Operasional & Hari
                    if (_field.operatingHours != null && _field.operatingHours!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(
                              Icons.access_time_outlined,
                              size: 16,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Jam Buka: ${_field.operatingHours!}',
                                  style: TextStyle(
                                    color: context.appColors.textSecondary,
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                                if (_field.operatingDays.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    _field.operatingDays.join(', '),
                                    style: TextStyle(
                                      color: context.appColors.textSecondary,
                                      fontSize: 11,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 10),

                    // Rating & Reviews
                    Row(
                      children: [
                        ...List.generate(5, (i) {
                          final star = i + 1;
                          IconData icon;
                          if (_field.rating >= star) {
                            icon = Icons.star_rounded;
                          } else if (_field.rating >= star - 0.5) {
                            icon = Icons.star_half_rounded;
                          } else {
                            icon = Icons.star_border_rounded;
                          }
                          return Icon(
                            icon,
                            size: 18,
                            color: const Color(0xFFF59E0B),
                          );
                        }),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _field.reviewCount == 0
                                ? 'Belum ada ulasan'
                                : '${_field.rating.toStringAsFixed(1)} (${_field.reviewCount} ulasan)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: context.appColors.textSecondary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),

                    // 4. Informasi / Deskripsi Venue
                    if (_field.description?.isNotEmpty == true) ...[
                      const SizedBox(height: 14),
                      const Text(
                        'Informasi Venue',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _field.description!,
                        style: TextStyle(
                          color: context.appColors.textSecondary,
                          height: 1.45,
                          fontSize: 13,
                        ),
                      ),
                    ],

                    // Fasilitas Venue
                    if (_field.fasilitas.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Fasilitas Venue',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 16,
                          children: _field.fasilitas
                              .map((facility) => FacilityBadge(name: facility))
                              .toList(),
                        ),
                      ),
                    ],

                    const SizedBox(height: 22),
                    _buildPromoSection(),

                    // 5. Galeri Foto Venue (Thumbnail Slider)
                    if (images.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Galeri Foto Venue',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => _openGallery(images, 0),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            icon: const Icon(Icons.open_in_full, size: 15),
                            label: Text('Lihat semua (${images.length})'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 90,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: images.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) => GestureDetector(
                            onTap: () => _openGallery(images, index),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: AppNetworkImage(
                                images[index],
                                width: 120,
                                height: 90,
                                fit: BoxFit.cover,
                                fallbackIcon: Icons.image_outlined,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],

                    // 6. Daftar Lapangan Tersedia
                    const SizedBox(height: 26),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Pilih Lapangan',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (_field.cheapestCourtPrice > 0)
                          Text(
                            'Mulai ${formatRupiah(_field.cheapestCourtPrice)}/jam',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (courtNumbers.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: context.appColors.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Text('Belum ada lapangan yang ditambahkan di venue ini.'),
                        ),
                      )
                    else ...[
                      _buildCourtRow(
                        courtNumbers.sublist(0, firstRowCount),
                      ),
                      if (secondRow.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _buildCourtRow(secondRow),
                      ],
                    ],

                    const SizedBox(height: 28),
                    _buildReviewsSection(),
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

  Widget _buildPromoSection() {
    final activePromos = _promos.where((p) {
      final status = (p.displayStatus ?? p.status ?? '').toLowerCase();
      if (status.contains('kedaluwarsa') || status.contains('expired') || status.contains('nonaktif') || status.contains('inactive')) {
        return false;
      }
      return true;
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Promo Tersedia',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PromoListScreen(
                      venueId: _field.id,
                      title: 'Promo ${_field.name}',
                    ),
                  ),
                );
              },
              child: const Text('Lihat semua'),
            ),
          ],
        ),
        if (activePromos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '${activePromos.length} promo aktif di venue ini',
              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
            ),
          ),
        SizedBox(height: 4),
        if (activePromos.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.appColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.appColors.border),
            ),
            child: Text('Venue ini belum memiliki promo aktif saat ini.', style: TextStyle(fontSize: 12, color: context.appColors.textSecondary)),
          )
        else
          SizedBox(
            height: 180,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: activePromos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final promo = activePromos[index];
                return _buildPromoCard(promo);
              },
            ),
          ),
      ],
    );
  }

  Widget _buildPromoCard(PromoModel promo) {
    final subtitle = promo.venueName?.isNotEmpty == true
        ? promo.venueName!
        : (promo.isGlobal ? 'Global ARENASPORTS' : 'Venue');
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PromoDetailScreen(promoId: promo.id, initialPromo: promo)),
        );
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 260,
        decoration: BoxDecoration(
          color: context.appColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Color(0xFFE5ECE7)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: Offset(0, 3))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 84,
              width: double.infinity,
              child: promo.bannerUrl != null
                  ? AppNetworkImage(promo.bannerUrl, fit: BoxFit.cover, fallbackIcon: Icons.local_offer_outlined)
                  : Container(
                      color: context.appColors.lightGreen,
                      alignment: Alignment.center,
                      child: Icon(Icons.local_offer_rounded, color: AppColors.primary, size: 30),
                    ),
            ),
            Padding(
              padding: EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(color: context.appColors.lightGreen, borderRadius: BorderRadius.circular(999)),
                        child: Text(promo.valueLabel ?? promo.typeLabel ?? 'Promo', style: TextStyle(color: Color(0xFF008F25), fontSize: 10, fontWeight: FontWeight.w700)),
                      ),
                      Spacer(),
                      if (promo.remainingQuota != null)
                        Text('Sisa ${promo.remainingQuota}', style: TextStyle(fontSize: 10, color: context.appColors.textSecondary)),
                    ],
                  ),
                  SizedBox(height: 6),
                  Text(promo.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: context.appColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text('$subtitle\n${promo.periodLabel ?? '-'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: context.appColors.textSecondary, height: 1.25)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCourtRow(List<int> courtNumbers) {
    return SizedBox(
      height: 340,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        itemCount: courtNumbers.length,
        separatorBuilder: (context, index) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final court = _field.courtFor(courtNumbers[index]);
          return _buildCourtCard(court);
        },
      ),
    );
  }

  Widget _buildCourtCard(CourtModel court) {
    final imageUrl = court.imageUrl ?? _field.imageUrl;
    final venueIsOperate = _field.isOperational;
    final venueIsOpenNow = _field.isOpenNow;
    final courtIsOperate = court.operationalStatus.toLowerCase() == 'beroperasi';
    final isOperate = venueIsOperate && courtIsOperate;
    final isMaintenance = const {'perbaikan', 'perawatan', 'maintenance'}
        .contains(court.operationalStatus.toLowerCase());
    final availabilityLabel = _normalizeAvailabilityLabel(
      _courtAvailabilityStatus[court.id] ?? court.availabilityStatus,
    );
    final isClosedNow = availabilityLabel == 'Tutup' || (!venueIsOpenNow && !isMaintenance);
    // Perbaikan tetap bisa dibuka untuk lihat detail, tapi booking dikunci di halaman detail.
    final canOpenDetail = isOperate || isMaintenance;
    final canOpenSchedule = canOpenDetail;

    return SizedBox(
      width: 240,
      child: Material(
        color: context.appColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: context.appColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: canOpenSchedule ? () => _openCourtSchedule(court) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  SizedBox(
                    height: 120,
                    width: double.infinity,
                    child: AppNetworkImage(
                      imageUrl,
                      fit: BoxFit.cover,
                      fallbackIcon: _field.type.toLowerCase().contains('badminton')
                          ? Icons.sports_tennis
                          : Icons.sports_soccer,
                      fallbackIconColor: AppColors.primary,
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Builder(
                      builder: (context) {
                        final label = isMaintenance
                            ? (court.operationalStatus.trim().isEmpty ? 'Perbaikan' : court.operationalStatus.trim())
                            : (!venueIsOperate
                                ? (_field.operationalStatus.trim().isNotEmpty
                                    ? _field.operationalStatus.trim()
                                    : 'Tidak Beroperasi')
                                : (!courtIsOperate
                                    ? (court.operationalStatus.trim().isNotEmpty
                                        ? court.operationalStatus.trim()
                                        : 'Tidak Beroperasi')
                                    : availabilityLabel));
                        final low = label.toLowerCase();
                        final isTersedia = low == 'tersedia';
                        final isPenuh = low == 'penuh';
                        final isTutup = low == 'tutup' || low.contains('tutup');
                        final color = isTersedia
                            ? AppColors.primary
                            : (isPenuh
                                ? Colors.orange.shade700
                                : (isTutup ? Colors.grey.shade600 : Colors.red.shade700));
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (court.areaType != null)
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          court.areaType!,
                          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        court.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        court.price > 0 ? '${formatRupiah(court.price)}/jam' : 'Harga belum tersedia',
                        style: const TextStyle(fontSize: 13, color: AppColors.primary, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            isMaintenance
                                ? Icons.build_circle_outlined
                                : (availabilityLabel == 'Tutup'
                                    ? Icons.schedule_rounded
                                    : (isClosedNow
                                        ? Icons.cancel
                                        : (isOperate ? Icons.check_circle : Icons.cancel))),
                            size: 14,
                            color: isMaintenance
                                ? Colors.orange.shade700
                                : (availabilityLabel == 'Tutup'
                                    ? Colors.grey.shade600
                                    : (isClosedNow
                                        ? Colors.orange.shade700
                                        : (isOperate ? AppColors.primary : Colors.red.shade700))),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              isMaintenance
                                  ? 'Sedang Perbaikan'
                                  : (availabilityLabel == 'Tutup'
                                      ? 'Jadwal Hari Ini Selesai'
                                      : (isClosedNow
                                          ? 'Tutup (Di Luar Jam)'
                                          : (isOperate ? 'Buka Sekarang' : 'Tidak Beroperasi'))),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: isMaintenance
                                    ? Colors.orange.shade700
                                    : (availabilityLabel == 'Tutup'
                                        ? Colors.grey.shade600
                                        : (isClosedNow
                                            ? Colors.orange.shade700
                                            : (isOperate ? AppColors.primary : Colors.red.shade700))),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      SizedBox(
                        width: double.infinity,
                        height: 38,
                        child: ElevatedButton(
                          onPressed: canOpenSchedule ? () => _openCourtSchedule(court) : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: canOpenSchedule ? AppColors.primary : Colors.grey.shade400,
                            disabledBackgroundColor: context.isDark
                                ? const Color(0xFF2B3A35)
                                : const Color(0xFFE2E8F0),
                            disabledForegroundColor: context.appColors.textSecondary,
                            foregroundColor: Colors.white,
                            minimumSize: Size.zero,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            elevation: 0,
                            textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          child: Text(
                            isMaintenance
                                ? 'Lihat Detail'
                                : (!venueIsOperate
                                    ? 'Venue Tutup'
                                    : (!isOperate ? 'Tidak Beroperasi' : 'Detail & Jadwal')),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  Widget _buildReviewsSection() {
    final reviews = _field.reviews;
    final average = _field.averageReviewRating;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.forum_outlined,
              color: AppColors.primary,
              size: 22,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Ulasan & Penilaian Pemain',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          'Pengalaman nyata dari pemain yang pernah menyewa ${_field.name}.',
          style: TextStyle(
            color: context.appColors.textSecondary,
            fontSize: 12,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FAF3),
            border: Border.all(color: const Color(0xFFCCE8D5)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Text(
                average.toStringAsFixed(1),
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF14532D),
                  height: 1,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildStars(average, size: 15),
                  const SizedBox(height: 4),
                  Text(
                    'Berdasarkan ${reviews.length} ulasan',
                    style: TextStyle(
                      color: context.appColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (reviews.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
            decoration: BoxDecoration(
              color: context.appColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE7ECE9)),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 38,
                  color: context.appColors.textSecondary,
                ),
                const SizedBox(height: 10),
                Text(
                  'Belum ada ulasan untuk venue ini.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: context.appColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Jadilah yang pertama memberikan penilaian setelah selesai bermain!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.appColors.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          ...reviews.map(_buildReviewTile),
      ],
    );
  }

  Widget _buildReviewTile(ReviewModel review) {
    final photoUrl = ApiConfig.resolveMediaUrl(review.userPhotoUrl);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7ECE9)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: const Color(0xFF168653),
            foregroundImage: photoUrl == null ? null : NetworkImage(photoUrl),
            onForegroundImageError: photoUrl == null ? null : (_, _) {},
            child: Text(
              review.initial,
              style: TextStyle(
                color: context.appColors.surface,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        review.userName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Color(0xFF163E28),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      review.relativeTime,
                      style: TextStyle(
                        fontSize: 10,
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _buildStars(review.rating.toDouble(), size: 13),
                    const SizedBox(width: 6),
                    Text(
                      '(${review.rating}/5)',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                if (review.message.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(
                    review.message,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.55,
                      color: context.appColors.textPrimary,
                    ),
                  ),
                ],
                if (review.replyMessage != null) ...[
                  const SizedBox(height: 9),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
                    decoration: BoxDecoration(
                      color: context.appColors.lightGreen,
                      border: const Border(
                        left: BorderSide(color: Color(0xFF168653), width: 3),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tanggapan Pengelola Venue',
                          style: TextStyle(
                            color: context.isDark
                                ? const Color(0xFF6EE7B7)
                                : const Color(0xFF166534),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          review.replyMessage!,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.45,
                            color: context.appColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStars(double rating, {double size = 14}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final star = index + 1;
        IconData icon;
        if (rating >= star) {
          icon = Icons.star_rounded;
        } else if (rating >= star - 0.5) {
          icon = Icons.star_half_rounded;
        } else {
          icon = Icons.star_border_rounded;
        }
        return Icon(icon, size: size, color: const Color(0xFFF59E0B));
      }),
    );
  }

  Widget _infoPill({
    required IconData icon,
    required String label,
    required Color background,
    required Color foreground,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  void _openGallery(List<String> images, int initialIndex) {
    PhotoGalleryScreen.open(
      context,
      images: images,
      initialIndex: initialIndex,
      title: _field.name,
    );
  }

  void _openCourtSchedule(CourtModel court) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CourtDetailScreen(court: court, venue: _field),
      ),
    );
  }
}






