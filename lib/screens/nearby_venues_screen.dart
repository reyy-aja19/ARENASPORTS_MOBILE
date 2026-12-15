import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/field_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/venue_card.dart';
import '../widgets/skeleton_loading.dart';
import 'detail_screen.dart';

/// Layar "Daftar Venue" - pencarian venue dengan filter dan peta sekitar.
class NearbyVenuesScreen extends StatefulWidget {
  const NearbyVenuesScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  State<NearbyVenuesScreen> createState() => _NearbyVenuesScreenState();
}

class _NearbyVenuesScreenState extends State<NearbyVenuesScreen> {
  static const String _historyKey = 'search_venue_history';
  static const List<String> _sports = ['Semua', 'Futsal', 'Badminton'];
  static const List<String> _priceOptions = ['Semua Harga', '< 50rb', '50rb - 100rb', '> 100rb'];
  static const List<String> _distanceOptions = ['Semua Jarak', '< 2 km', '2 - 5 km', '> 5 km'];
  static const List<String> _ratingOptions = ['Semua Rating', '4.5+', '4.0+', '3.5+'];
  static const List<String> _areaOptions = ['Semua Tipe', 'Indoor', 'Outdoor'];

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _debounce;

  Position? _position;
  bool _loadingLocation = true;

  List<FieldModel> _allVenues = const [];
  List<FieldModel> _results = const [];
  List<FieldModel> _nearbyRecommendations = const [];
  bool _loadingVenues = true;
  String? _venuesError;

  String _sport = 'Semua';
  String _price = 'Semua Harga';
  String _distance = 'Semua Jarak';
  String _rating = 'Semua Rating';
  String _area = 'Semua Tipe';
  List<String> _history = [];

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.initialQuery ?? '';
    _loadHistory();
    _detectLocation();
    _loadVenues();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_historyKey) ?? [];
    if (!mounted) return;
    setState(() => _history = list);
  }

  Future<void> _saveHistory(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_historyKey) ?? [];
    list.removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    list.insert(0, q);
    final trimmed = list.take(8).toList();
    await prefs.setStringList(_historyKey, trimmed);
    if (!mounted) return;
    setState(() => _history = trimmed);
  }

  Future<void> _clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey);
    if (!mounted) return;
    setState(() => _history = []);
  }

  Future<void> _detectLocation({bool userInitiated = false}) async {
    setState(() => _loadingLocation = true);
    try {
      final position = await LocationService.currentPosition(requestIfNeeded: userInitiated);
      if (!mounted) return;
      setState(() {
        _position = position;
        _loadingLocation = false;
      });
      unawaited(_loadVenues());
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _position = null;
        _loadingLocation = false;
      });
      await _loadVenues();
      if (userInitiated) await _promptEnableLocation(e.message);
    }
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
          query: _searchController.text.trim(),
          lat: _position?.latitude,
          lng: _position?.longitude,
        ),
      );
      if (!mounted) return;
      venues.sort((a, b) {
        final da = _distanceTo(a);
        final db = _distanceTo(b);
        if (da == null && db == null) return a.name.compareTo(b.name);
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
      setState(() {
        _allVenues = venues;
        _loadingVenues = false;
        _applyFilters();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingVenues = false;
        _venuesError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingVenues = false;
        _venuesError = 'Gagal memuat daftar venue. Coba lagi.';
      });
    }
  }

  double? _distanceTo(FieldModel venue) {
    if (venue.distanceKm != null) return venue.distanceKm! * 1000;
    final position = _position;
    final lat = venue.latitude;
    final lng = venue.longitude;
    if (position == null || lat == null || lng == null || !lat.isFinite || !lng.isFinite) return null;
    return Geolocator.distanceBetween(position.latitude, position.longitude, lat, lng);
  }

  bool _matchesSport(FieldModel f) {
    if (_sport == 'Semua') return true;
    final s = _sport.toLowerCase();
    return f.sports.any((x) => x.toLowerCase().contains(s)) || f.type.toLowerCase().contains(s);
  }

  bool _matchesPrice(FieldModel f) {
    final p = f.cheapestCourtPrice;
    if (p <= 0) return _price == 'Semua Harga';
    switch (_price) {
      case '< 50rb':
        return p < 50000;
      case '50rb - 100rb':
        return p >= 50000 && p <= 100000;
      case '> 100rb':
        return p > 100000;
      default:
        return true;
    }
  }

  bool _matchesDistance(FieldModel f) {
    final d = _distanceTo(f);
    if (d == null) return _distance == 'Semua Jarak';
    final km = d / 1000;
    switch (_distance) {
      case '< 2 km':
        return km < 2;
      case '2 - 5 km':
        return km >= 2 && km <= 5;
      case '> 5 km':
        return km > 5;
      default:
        return true;
    }
  }

  bool _matchesRating(FieldModel f) {
    final r = f.rating;
    switch (_rating) {
      case '4.5+':
        return r >= 4.5;
      case '4.0+':
        return r >= 4.0;
      case '3.5+':
        return r >= 3.5;
      default:
        return true;
    }
  }

  bool _matchesArea(FieldModel f) {
    if (_area == 'Semua Tipe') return true;
    final want = _area.toLowerCase();
    final types = f.courts.map((c) => (c.areaType ?? '').toLowerCase()).where((t) => t.isNotEmpty);
    if (types.isEmpty) return false;
    return types.any((t) => t.contains(want));
  }

  void _applyFilters() {
    final q = _searchController.text.trim().toLowerCase();
    final filtered = _allVenues.where((f) {
      final hay = '${f.name} ${f.city ?? ''} ${f.address ?? ''} ${f.sports.join(' ')} ${f.type}'.toLowerCase();
      final matchesQuery = q.isEmpty || hay.contains(q);
      return matchesQuery && _matchesSport(f) && _matchesPrice(f) && _matchesDistance(f) && _matchesRating(f) && _matchesArea(f);
    }).toList();

    final nearby = _allVenues.where((f) => _distanceTo(f) != null).toList()
      ..sort((a, b) => (_distanceTo(a) ?? double.infinity).compareTo(_distanceTo(b) ?? double.infinity));

    setState(() {
      _results = filtered;
      _nearbyRecommendations = nearby.take(6).toList();
    });
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _loadVenues();
    });
  }

  void _submitSearch(String value) {
    _debounce?.cancel();
    _saveHistory(value);
    _loadVenues();
  }

  void _applyHistory(String value) {
    _searchController.text = value;
    _searchController.selection = TextSelection.collapsed(offset: value.length);
    _submitSearch(value);
  }

  void _resetFilters() {
    setState(() {
      _sport = 'Semua';
      _price = 'Semua Harga';
      _distance = 'Semua Jarak';
      _rating = 'Semua Rating';
      _area = 'Semua Tipe';
    });
    _applyFilters();
  }

  bool get _hasActiveFilters =>
      _sport != 'Semua' || _price != 'Semua Harga' || _distance != 'Semua Jarak' || _rating != 'Semua Rating' || _area != 'Semua Tipe';

  @override
  Widget build(BuildContext context) {
    final queryEmpty = _searchController.text.trim().isEmpty;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Daftar Venue'),
        backgroundColor: AppColors.surface,
      ),
      body: ArenaRefreshIndicator(
        onRefresh: () async {
          await _detectLocation(userInitiated: false);
          await _loadVenues();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(AppSpacing.page, 12, AppSpacing.page, 24),
          children: [
            _buildSearchBar(),
            const SizedBox(height: 14),
            _buildSportChips(),
            const SizedBox(height: 12),
            _buildFilterRow(),
            if (_hasActiveFilters) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _resetFilters,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Reset filter'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (_position != null) ...[
              _buildNearbyMap(),
              const SizedBox(height: 20),
            ],
            if (_history.isNotEmpty && queryEmpty) ...[
              _buildHistory(),
              const SizedBox(height: 20),
            ],
            if (queryEmpty && _nearbyRecommendations.isNotEmpty && !_hasActiveFilters) ...[
              SectionHeader(
                title: 'Rekomendasi Terdekat',
                subtitle: _position == null ? 'Aktifkan lokasi untuk hasil yang lebih akurat.' : 'Venue dekat dari lokasi kamu saat ini.',
                actionLabel: _position == null ? 'Aktifkan' : null,
                onAction: _position == null ? () => _detectLocation(userInitiated: true) : null,
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 204,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _nearbyRecommendations.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final v = _nearbyRecommendations[index];
                    return SizedBox(
                      width: 188,
                      child: VenueCard(
                        field: v,
                        distanceMeters: _distanceTo(v),
                        onTap: () => _openVenue(v),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 24),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    queryEmpty && !_hasActiveFilters ? 'Semua Venue' : 'Hasil Pencarian',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.lightGreen, borderRadius: BorderRadius.circular(999)),
                  child: Text('${_results.length} venue', style: const TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _position == null ? 'Menampilkan venue berdasarkan pencarian dan filter.' : 'Diurutkan berdasarkan jarak terdekat dari lokasimu.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            if (_loadingVenues)
              const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: HomeVenuesSkeleton())
            else if (_venuesError != null)
              AppSurfaceCard(
                child: Column(children: [
                  Text(_venuesError!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
                  const SizedBox(height: 8),
                  TextButton.icon(onPressed: _loadVenues, icon: const Icon(Icons.refresh), label: const Text('Coba lagi')),
                ]),
              )
            else if (_results.isEmpty)
              AppEmptyState(
                icon: Icons.search_off_rounded,
                title: 'Venue tidak ditemukan',
                message: 'Coba kata kunci lain atau ubah filter pencarianmu.',
                actionLabel: _hasActiveFilters ? 'Reset filter' : null,
                onAction: _hasActiveFilters ? _resetFilters : null,
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _results.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 204 *
                      MediaQuery.textScalerOf(context)
                          .scale(1.0)
                          .clamp(1.0, 1.25),
                ),
                itemBuilder: (context, index) {
                  final venue = _results[index];
                  return VenueCard(
                    field: venue,
                    distanceMeters: _distanceTo(venue),
                    onTap: () => _openVenue(venue),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return TextField(
      controller: _searchController,
      focusNode: _searchFocus,
      onChanged: _onSearchChanged,
      onSubmitted: _submitSearch,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Cari venue, lokasi, atau olahraga',
        prefixIcon: const Icon(Icons.search_rounded, color: AppColors.textSecondary),
        suffixIcon: _searchController.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
                onPressed: () {
                  _searchController.clear();
                  _onSearchChanged('');
                  _loadVenues();
                },
              )
            : IconButton(
                icon: Icon(_loadingLocation ? Icons.my_location_rounded : Icons.my_location_rounded,
                    color: _position != null ? AppColors.primary : AppColors.textSecondary),
                tooltip: 'Gunakan lokasi',
                onPressed: _loadingLocation ? null : () => _detectLocation(userInitiated: true),
              ),
      ),
    );
  }

  Widget _buildSportChips() {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _sports.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final s = _sports[index];
          final selected = _sport == s;
          return ChoiceChip(
            label: Text(s == 'Semua' ? 'Semua' : s),
            selected: selected,
            onSelected: (_) {
              setState(() => _sport = s);
              _applyFilters();
            },
            selectedColor: AppColors.lightGreen,
            labelStyle: TextStyle(
              color: selected ? AppColors.primary : AppColors.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
            backgroundColor: AppColors.surface,
            side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
            showCheckmark: false,
          );
        },
      ),
    );
  }

  Widget _buildFilterRow() {
    Widget pill(String label, String value, List<String> options, ValueChanged<String> onPick) {
      final active = value != options.first;
      return InkWell(
        onTap: () => _showFilterSheet(label, options, value, onPick),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: active ? AppColors.lightGreen : AppColors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? AppColors.primary : AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                active ? value : label,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: active ? AppColors.primary : AppColors.textPrimary),
              ),
              const SizedBox(width: 4),
              Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: active ? AppColors.primary : AppColors.textSecondary),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          pill('Harga', _price, _priceOptions, (v) { setState(() => _price = v); _applyFilters(); }),
          const SizedBox(width: 8),
          pill('Jarak', _distance, _distanceOptions, (v) { setState(() => _distance = v); _applyFilters(); }),
          const SizedBox(width: 8),
          pill('Rating', _rating, _ratingOptions, (v) { setState(() => _rating = v); _applyFilters(); }),
          const SizedBox(width: 8),
          pill('Indoor/Outdoor', _area, _areaOptions, (v) { setState(() => _area = v); _applyFilters(); }),
        ],
      ),
    );
  }

  void _showFilterSheet(String title, List<String> options, String current, ValueChanged<String> onPick) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(99)))),
              const SizedBox(height: 14),
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 10),
              RadioGroup<String>(
                groupValue: current,
                onChanged: (v) {
                  if (v == null) return;
                  Navigator.pop(ctx);
                  onPick(v);
                },
                child: Column(
                  children: options
                      .map((o) => RadioListTile<String>(
                            value: o,
                            activeColor: AppColors.primary,
                            contentPadding: EdgeInsets.zero,
                            title: Text(o, style: const TextStyle(fontSize: 14, color: AppColors.textPrimary)),
                          ))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNearbyMap() {
    final position = _position;
    if (position == null) return const SizedBox.shrink();

    final center = ll.LatLng(position.latitude, position.longitude);
    final venueMarkers = _results
        .where((v) => v.latitude != null && v.longitude != null)
        .take(40)
        .map((venue) {
      final point = ll.LatLng(venue.latitude!, venue.longitude!);
      return Marker(
        point: point,
        width: 42,
        height: 42,
        child: GestureDetector(
          onTap: () => _openVenue(venue),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primary, width: 2),
              boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2))],
            ),
            child: const Icon(Icons.location_on, color: AppColors.primary, size: 24),
          ),
        ),
      );
    }).toList();

    return AppSurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Peta Venue di Sekitarmu',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: AppColors.lightGreen, borderRadius: BorderRadius.circular(999)),
                child: Text('${venueMarkers.length} venue', style: const TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            venueMarkers.isEmpty
                ? 'Lokasi aktif, tapi belum ada venue dengan koordinat pada hasil ini.'
                : 'Ketuk pin hijau untuk membuka detail venue.',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 220,
              child: FlutterMap(
                options: MapOptions(initialCenter: center, initialZoom: 13),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.arenasports.mobile',
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: center,
                        width: 44,
                        height: 44,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
                          ),
                          child: const Icon(Icons.my_location, color: Colors.white, size: 20),
                        ),
                      ),
                      ...venueMarkers,
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistory() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Riwayat Pencarian', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            ),
            TextButton(onPressed: _clearHistory, child: const Text('Hapus', style: TextStyle(color: AppColors.textSecondary))),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _history.map((h) => ActionChip(
                avatar: const Icon(Icons.history_rounded, size: 16, color: AppColors.textSecondary),
                label: Text(h),
                onPressed: () => _applyHistory(h),
                backgroundColor: AppColors.surface,
                side: const BorderSide(color: AppColors.border),
                labelStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              )).toList(),
        ),
      ],
    );
  }

  void _openVenue(FieldModel venue) {
    _saveHistory(_searchController.text.trim());
    Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(field: venue)));
  }
}

