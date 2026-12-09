import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/field_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../utils/currency_format.dart';
import '../widgets/app_network_image.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/photo_gallery_screen.dart';
import 'detail_screen.dart';

/// Daftar venue di sekitar pengguna, diurutkan berdasarkan jarak GPS.
class NearbyVenuesScreen extends StatefulWidget {
  const NearbyVenuesScreen({super.key});

  @override
  State<NearbyVenuesScreen> createState() => _NearbyVenuesScreenState();
}

class _NearbyVenuesScreenState extends State<NearbyVenuesScreen> {
  static const Color _green = Color(0xFF00A32A);
  static const Color _dark = Color(0xFF1E2A2B);
  static const Color _background = Color(0xFFF5F7FA);

  Position? _position;
  String? _locationName;
  String? _locationError;
  bool _loadingLocation = true;

  List<FieldModel> _venues = const [];
  bool _loadingVenues = false;
  String? _venuesError;

  @override
  void initState() {
    super.initState();
    _loadVenues();
    _detectLocation();
  }

  Future<void> _detectLocation({bool userInitiated = false}) async {
    setState(() {
      _loadingLocation = true;
      _locationError = null;
    });

    try {
      final position = await LocationService.currentPosition();
      if (!mounted) return;

      setState(() {
        _position = position;
        _locationName = null;
        _loadingLocation = false;
      });

      unawaited(_loadVenues());
      unawaited(_resolveLocationName(position));
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLocation = false;
        _locationError = e.message;
      });
      if (userInitiated) {
        await _promptEnableLocation(e.message);
      }
    }
  }

  Future<void> _resolveLocationName(Position position) async {
    final name = await LocationService.describe(position);
    if (!mounted) return;
    setState(() => _locationName = name);
  }

  Future<void> _promptEnableLocation(String message) async {
    if (!mounted) return;
    final lower = message.toLowerCase();
    final serviceOff = lower.contains('layanan lokasi') || lower.contains('gps');
    final deniedForever = lower.contains('ditolak permanen') || lower.contains('pengaturan');
    if (!serviceOff && !deniedForever) return;

    final actionLabel = deniedForever ? 'Buka Pengaturan' : 'Nyalakan Lokasi';
    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Lokasi diperlukan'),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Nanti')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(actionLabel)),
        ],
      ),
    );
    if (shouldOpen == true) {
      if (deniedForever) {
        await Geolocator.openAppSettings();
      } else {
        await Geolocator.openLocationSettings();
      }
    }
  }

  Future<void> _loadVenues() async {
    setState(() {
      _loadingVenues = true;
      _venuesError = null;
    });

    try {
      final venues = List<FieldModel>.from(
        await ApiService.instance.venues(
          lat: _position?.latitude,
          lng: _position?.longitude,
        ),
      );
      if (!mounted) return;

      venues.sort((a, b) {
        final distanceA = _distanceTo(a);
        final distanceB = _distanceTo(b);
        if (distanceA == null) return distanceB == null ? 0 : 1;
        if (distanceB == null) return -1;
        return distanceA.compareTo(distanceB);
      });

      setState(() {
        _venues = venues;
        _loadingVenues = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingVenues = false;
        _venuesError = e.message;
      });
    }
  }

  double? _distanceTo(FieldModel venue) {
    if (venue.distanceKm != null) return venue.distanceKm;
    final position = _position;
    final latitude = venue.latitude;
    final longitude = venue.longitude;
    if (position == null ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite) {
      return null;
    }
    return Geolocator.distanceBetween(
          position.latitude,
          position.longitude,
          latitude,
          longitude,
        ) /
        1000;
  }



  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        title: const Text('Venue Terdekat'),
        backgroundColor: Colors.white,
        foregroundColor: _dark,
        actions: [
          IconButton(
            tooltip: 'Perbarui lokasi',
            onPressed: _loadingLocation ? null : () => _detectLocation(userInitiated: true),
            icon: const Icon(Icons.my_location_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: _green,
          onRefresh: () async {
            await Future.wait([_loadVenues(), _detectLocation(userInitiated: true)]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              _buildLocationCard(),
              const SizedBox(height: 18),
              _buildSectionHeader(),
              const SizedBox(height: 12),
              if (_loadingVenues)
                const SkeletonListPage(
                  itemCount: 4,
                  itemHeight: 110,
                  hasHeader: false,
                  padding: EdgeInsets.symmetric(vertical: 8),
                )
              else if (_venuesError != null)
                _buildVenuesError()
              else if (_venues.isEmpty)
                _buildEmptyVenues()
              else ...[
                _buildVenueMap(),
                const SizedBox(height: 16),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _venues.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.72,
                  ),
                  itemBuilder: (context, index) => _buildVenueCard(_venues[index]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLocationCard() {
    final position = _position;
    final subtitle = _loadingLocation
        ? 'Mendeteksi lokasi kamu...'
        : _locationError ??
              (_locationName ?? 'Lokasi ditemukan, nama daerah tidak tersedia');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(
              color: Color(0xFFEAF7EE),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _locationError == null
                  ? Icons.near_me_rounded
                  : Icons.location_off_outlined,
              color: _locationError == null ? _green : Colors.orange,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Lokasi Kamu',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: _dark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: _locationError == null
                        ? Colors.grey.shade700
                        : Colors.orange.shade800,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                if (position != null) ...[
                  const SizedBox(height: 5),
                  Text(
                    '${position.latitude.toStringAsFixed(5)}, '
                    '${position.longitude.toStringAsFixed(5)}',
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
          if (_loadingLocation)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: _green),
            )
          else
            TextButton(
              onPressed: () => _detectLocation(userInitiated: true),
              child: const Text('Perbarui'),
            ),
        ],
      ),
    );
  }

  Widget _buildLocationError() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.location_off_outlined,
            size: 48,
            color: Colors.orange,
          ),
          const SizedBox(height: 12),
          Text(
            _locationError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade700, height: 1.5),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _detectLocation,
            style: FilledButton.styleFrom(backgroundColor: _green),
            icon: const Icon(Icons.my_location_rounded),
            label: const Text('Aktifkan Lokasi'),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader() {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _position == null ? 'Semua Venue' : 'Venue di Sekitar Kamu',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: _dark,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _position == null
                    ? 'Aktifkan lokasi untuk mengurutkan berdasarkan jarak'
                    : 'Diurutkan dari lokasi kamu saat ini',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF7EE),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '${_venues.length} venue',
            style: const TextStyle(
              color: Color(0xFF25613C),
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVenueMap() {
    final venuesWithCoords = _venues
        .where((v) => v.latitude != null && v.longitude != null)
        .toList();
    if (venuesWithCoords.isEmpty && _position == null) {
      return const SizedBox.shrink();
    }

    final center = _position != null
        ? LatLng(_position!.latitude, _position!.longitude)
        : LatLng(venuesWithCoords.first.latitude!, venuesWithCoords.first.longitude!);

    final markers = <Marker>[
      if (_position != null)
        Marker(
          point: LatLng(_position!.latitude, _position!.longitude),
          width: 36,
          height: 36,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.blue.withValues(alpha: 0.2),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const Icon(Icons.my_location, color: Colors.blue, size: 20),
          ),
        ),
      ...venuesWithCoords.map(
        (venue) => Marker(
          point: LatLng(venue.latitude!, venue.longitude!),
          width: 40,
          height: 40,
          child: GestureDetector(
            onTap: () => _openDetail(venue),
            child: const Icon(Icons.location_pin, color: _green, size: 40),
          ),
        ),
      ),
    ];

    return Container(
      height: 220,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      clipBehavior: Clip.antiAlias,
      child: FlutterMap(
        options: MapOptions(
          initialCenter: center,
          initialZoom: _position != null ? 13 : 12,
        ),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.example.penyewaan_lapangan',
          ),
          MarkerLayer(markers: markers),
          const RichAttributionWidget(
            attributions: [TextSourceAttribution('OpenStreetMap contributors')],
          ),
        ],
      ),
    );
  }

  Widget _buildVenuesError() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          const Icon(Icons.cloud_off, size: 46, color: Colors.grey),
          const SizedBox(height: 10),
          Text(
            _venuesError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade700),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loadVenues,
            style: FilledButton.styleFrom(backgroundColor: _green),
            icon: const Icon(Icons.refresh),
            label: const Text('Coba Lagi'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyVenues() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          const Icon(Icons.storefront_outlined, size: 48, color: Colors.grey),
          const SizedBox(height: 10),
          Text(
            'Belum ada venue aktif di sekitar kamu.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade700),
          ),
        ],
      ),
    );
  }

  Widget _buildVenueCard(FieldModel venue) {
    final distance = _distanceTo(venue);
    final location = (venue.address ?? venue.city ?? 'Alamat belum tersedia').trim();
    final sportLabel = venue.sports.isNotEmpty ? venue.sports.first : venue.type;

    return InkWell(
      onTap: () => _openDetail(venue),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                AppNetworkImage(
                  venue.imageUrl,
                  width: double.infinity,
                  height: 112,
                  fit: BoxFit.cover,
                  fallbackIcon: venue.type.toLowerCase().contains('badminton')
                      ? Icons.sports_tennis_rounded
                      : Icons.sports_soccer_rounded,
                  fallbackIconColor: _green,
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: _smallBadge(
                    sportLabel,
                    background: Colors.white.withValues(alpha: 0.95),
                    foreground: _dark,
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: _smallBadge(
                    '${venue.courtCount} lapangan',
                    background: Colors.black.withValues(alpha: 0.55),
                    foreground: Colors.white,
                  ),
                ),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      venue.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        height: 1.25,
                        color: _dark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.location_on_outlined, size: 12, color: Colors.grey.shade500),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      venue.cheapestCourtPrice > 0
                          ? 'Mulai ${formatRupiah(venue.cheapestCourtPrice)}'
                          : 'Harga lihat detail',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: venue.cheapestCourtPrice > 0 ? _green : Colors.grey.shade600,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text('/ jam', style: TextStyle(color: Colors.grey.shade600, fontSize: 10)),
                        const Spacer(),
                        if (distance != null)
                          _smallBadge(
                            distance < 1
                                ? '${(distance * 1000).round()} m'
                                : '${distance.toStringAsFixed(1)} km',
                            background: const Color(0xFFEAF7EE),
                            foreground: const Color(0xFF25613C),
                            icon: Icons.near_me_outlined,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _smallBadge(
    String text, {
    required Color background,
    required Color foreground,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: foreground),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: foreground, fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoHeader(FieldModel venue, List<String> images) {
    if (images.isEmpty) {
      return Container(
        height: 160,
        width: double.infinity,
        color: const Color(0xFFEAF2ED),
        child: Icon(
          venue.type.toLowerCase().contains('badminton')
              ? Icons.sports_tennis_rounded
              : Icons.sports_soccer_rounded,
          size: 54,
          color: _green,
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 175,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AppNetworkImage(
                images.first,
                fit: BoxFit.cover,
                fallbackIcon: Icons.image_not_supported_outlined,
                fallbackIconColor: Colors.grey,
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.45),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 14,
                bottom: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.photo_library_outlined,
                        color: Colors.white,
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${images.length} foto',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                right: 14,
                bottom: 12,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    onTap: () => _openGallery(venue, images),
                    borderRadius: BorderRadius.circular(999),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.fullscreen_rounded,
                            size: 15,
                            color: Color(0xFF25613C),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Lihat semua',
                            style: TextStyle(
                              color: Color(0xFF25613C),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(onTap: () => _openGallery(venue, images)),
                ),
              ),
            ],
          ),
        ),
        if (images.length > 1)
          SizedBox(
            height: 62,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              itemCount: images.length,
              separatorBuilder: (_, _) => const SizedBox(width: 7),
              itemBuilder: (context, index) => GestureDetector(
                onTap: () => _openGallery(venue, images, initialIndex: index),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: AppNetworkImage(
                    images[index],
                    width: 58,
                    height: 54,
                    fit: BoxFit.cover,
                    fallbackIcon: Icons.image_outlined,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _infoChip(IconData icon, String label, {Color? color}) {
    final foreground = color ?? const Color(0xFF25613C);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(
    String text, {
    required Color background,
    required Color foreground,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  void _openGallery(
    FieldModel venue,
    List<String> images, {
    int initialIndex = 0,
  }) {
    PhotoGalleryScreen.open(
      context,
      images: images,
      initialIndex: initialIndex,
      title: venue.name,
    );
  }

  void _openDetail(FieldModel venue) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DetailScreen(field: venue)),
    );
  }
}
