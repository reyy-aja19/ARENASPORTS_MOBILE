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
  const NearbyVenuesScreen({
    super.key,
    this.initialQuery,
    this.initialSport = 'Semua',
    this.initialMinPrice = 0,
    this.initialMaxPrice = 500000,
    this.initialMaxDistanceKm,
    this.initialMinRating = 0,
    this.initialSort = 'nearest',
  });

  final String? initialQuery;
  final String initialSport;
  final double initialMinPrice;
  final double initialMaxPrice;
  final double? initialMaxDistanceKm;
  final double initialMinRating;
  final String initialSort;

  @override
  State<NearbyVenuesScreen> createState() => _NearbyVenuesScreenState();
}

class _NearbyVenuesScreenState extends State<NearbyVenuesScreen> {
  static const String _historyKey = 'search_venue_history';
  static const double _maxPriceLimit = 500000;
  static const List<String> _priceOptions = [
    'Semua Harga',
    '< 50rb',
    '50rb - 100rb',
    '> 100rb',
  ];
  static const List<String> _distanceOptions = [
    'Semua Jarak',
    '< 2 km',
    '2 - 5 km',
    '> 5 km',
  ];
  static const List<String> _ratingOptions = [
    'Semua Rating',
    '4.5+',
    '4.0+',
    '3.5+',
    '3.0+',
  ];
  static const List<String> _areaOptions = ['Semua Tipe', 'Indoor', 'Outdoor'];
  static const List<String> _sortOptions = [
    'Default',
    'Terdekat',
    'Termurah',
    'Termahal',
    'Nama A-Z',
  ];
  static const Map<String, String> _sortLabelByKey = {
    'default': 'Default',
    'nearest': 'Terdekat',
    'cheapest': 'Termurah',
    'expensive': 'Termahal',
    'name': 'Nama A-Z',
  };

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
  double _minPrice = 0;
  double _maxPrice = _maxPriceLimit;
  String _distance = 'Semua Jarak';
  double? _minDistanceKm;
  double? _maxDistanceKm;
  String _rating = 'Semua Rating';
  double _minRating = 0;
  String _area = 'Semua Tipe';
  String _sort = 'Terdekat';
  List<String> _history = [];

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.initialQuery ?? '';
    _sport = widget.initialSport.trim().isEmpty
        ? 'Semua'
        : widget.initialSport.trim();
    _minPrice = widget.initialMinPrice.clamp(0, _maxPriceLimit).toDouble();
    _maxPrice = widget.initialMaxPrice
        .clamp(_minPrice, _maxPriceLimit)
        .toDouble();
    if (_minPrice > 0 || _maxPrice < _maxPriceLimit) {
      _price = _priceRangeLabel();
    }
    final initialMaxDistance = widget.initialMaxDistanceKm;
    if (initialMaxDistance != null && initialMaxDistance > 0) {
      _maxDistanceKm = initialMaxDistance;
      _distance = 'Maks ${_formatNumber(initialMaxDistance)} km';
    }
    _minRating = widget.initialMinRating;
    if (_minRating > 0) {
      _rating = '${_formatRating(_minRating)}+';
    }
    _sort = _sortLabelByKey[widget.initialSort] ?? 'Terdekat';
    _loadHistory();
    _detectLocation();
    _loadVenues();
  }

  String _formatNumber(double value) {
    return value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(1);
  }

  String _formatRating(double value) {
    return value == value.roundToDouble()
        ? value.toStringAsFixed(1)
        : value.toStringAsFixed(1);
  }

  String _compactPrice(double value) {
    final amount = value.round();
    if (amount >= 1000 && amount % 1000 == 0) {
      return '${amount ~/ 1000}rb';
    }
    return amount.toString();
  }

  String _priceRangeLabel() {
    return 'Rp ${_compactPrice(_minPrice)} - Rp ${_compactPrice(_maxPrice)}';
  }

  List<String> get _sports {
    final seen = <String>{};
    final result = <String>['Semua'];
    for (final field in _allVenues) {
      final list = field.sports.isNotEmpty ? field.sports : [field.type];
      for (final raw in list) {
        for (final piece in raw.split(',')) {
          final clean = piece.trim();
          if (clean.isEmpty) continue;
          final key = clean.toLowerCase();
          if (key == 'umum' || key.contains('&')) continue;
          if (seen.add(key)) result.add(clean);
        }
      }
    }
    return result;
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
      final position = await LocationService.currentPosition(
        requestIfNeeded: userInitiated,
      );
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
    final serviceOff =
        lower.contains('layanan lokasi') || lower.contains('gps');
    final deniedForever =
        lower.contains('ditolak permanen') || lower.contains('pengaturan');
    if (!serviceOff && !deniedForever) return;
    final actionLabel = deniedForever ? 'Buka Pengaturan' : 'Nyalakan Lokasi';
    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Lokasi diperlukan'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Nanti'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(actionLabel),
          ),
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
        if (_sport != 'Semua' &&
            !_sports.any((s) => s.toLowerCase() == _sport.toLowerCase())) {
          _sport = 'Semua';
        }
      });
      _applyFilters();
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
    if (position == null ||
        lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite) {
      return null;
    }
    return Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      lat,
      lng,
    );
  }

  bool _matchesSport(FieldModel f) {
    if (_sport == 'Semua') return true;
    final s = _sport.toLowerCase();
    return f.sports.any((x) => x.toLowerCase().contains(s)) ||
        f.type.toLowerCase().contains(s);
  }

  bool get _hasPriceFilter => _minPrice > 0 || _maxPrice < _maxPriceLimit;

  bool get _hasDistanceFilter =>
      _minDistanceKm != null || _maxDistanceKm != null;

  bool _matchesPrice(FieldModel f) {
    final p = f.cheapestCourtPrice;
    if (!_hasPriceFilter) return true;
    if (p <= 0) return false;
    return p >= _minPrice && p <= _maxPrice;
  }

  bool _matchesDistance(FieldModel f) {
    if (!_hasDistanceFilter) return true;
    final d = _distanceTo(f);
    if (d == null) return false;
    final km = d / 1000;
    if (_minDistanceKm != null && km < _minDistanceKm!) return false;
    if (_maxDistanceKm != null && km > _maxDistanceKm!) return false;
    return true;
  }

  bool _matchesRating(FieldModel f) {
    if (_minRating <= 0) return true;
    return f.rating >= _minRating;
  }

  bool _matchesArea(FieldModel f) {
    if (_area == 'Semua Tipe') return true;
    final want = _area.toLowerCase();
    final types = f.courts
        .map((c) => (c.areaType ?? '').toLowerCase())
        .where((t) => t.isNotEmpty);
    if (types.isEmpty) return false;
    return types.any((t) => t.contains(want));
  }

  void _applyFilters() {
    final q = _searchController.text.trim().toLowerCase();
    final filtered = _allVenues.where((f) {
      final hay =
          '${f.name} ${f.city ?? ''} ${f.address ?? ''} ${f.sports.join(' ')} ${f.type}'
              .toLowerCase();
      final matchesQuery = q.isEmpty || hay.contains(q);
      return matchesQuery &&
          _matchesSport(f) &&
          _matchesPrice(f) &&
          _matchesDistance(f) &&
          _matchesRating(f) &&
          _matchesArea(f);
    }).toList();

    filtered.sort((a, b) {
      int compareDistance() {
        final da = _distanceTo(a);
        final db = _distanceTo(b);
        if (da == null && db == null) return a.name.compareTo(b.name);
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      }

      int comparePrice() =>
          a.cheapestCourtPrice.compareTo(b.cheapestCourtPrice);
      int compareName() => a.name.toLowerCase().compareTo(b.name.toLowerCase());

      switch (_sort) {
        case 'Default':
          return 0;
        case 'Termurah':
          final cmp = comparePrice();
          return cmp != 0 ? cmp : compareDistance();
        case 'Termahal':
          final cmp = comparePrice();
          return cmp != 0 ? -cmp : compareDistance();
        case 'Nama A-Z':
          final cmp = compareName();
          return cmp != 0 ? cmp : compareDistance();
        case 'Terdekat':
        default:
          final cmp = compareDistance();
          if (cmp != 0) return cmp;
          return comparePrice();
      }
    });

    final nearby = _allVenues.where((f) => _distanceTo(f) != null).toList()
      ..sort(
        (a, b) => (_distanceTo(a) ?? double.infinity).compareTo(
          _distanceTo(b) ?? double.infinity,
        ),
      );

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
      _minPrice = 0;
      _maxPrice = _maxPriceLimit;
      _distance = 'Semua Jarak';
      _minDistanceKm = null;
      _maxDistanceKm = null;
      _rating = 'Semua Rating';
      _minRating = 0;
      _area = 'Semua Tipe';
      _sort = 'Terdekat';
    });
    _applyFilters();
  }

  bool get _hasActiveFilters =>
      _sport != 'Semua' ||
      _hasPriceFilter ||
      _hasDistanceFilter ||
      _minRating > 0 ||
      _area != 'Semua Tipe' ||
      _sort != 'Terdekat';

  void _onPricePicked(String value) {
    setState(() {
      _price = value;
      switch (value) {
        case 'Semua Harga':
          _minPrice = 0;
          _maxPrice = _maxPriceLimit;
          break;
        case '< 50rb':
          _minPrice = 0;
          _maxPrice = 49999;
          break;
        case '50rb - 100rb':
          _minPrice = 50000;
          _maxPrice = 100000;
          break;
        case '> 100rb':
          _minPrice = 100001;
          _maxPrice = _maxPriceLimit;
          break;
        default:
          break;
      }
    });
    _applyFilters();
  }

  void _onDistancePicked(String value) {
    setState(() {
      _distance = value;
      switch (value) {
        case 'Semua Jarak':
          _minDistanceKm = null;
          _maxDistanceKm = null;
          break;
        case '< 2 km':
          _minDistanceKm = null;
          _maxDistanceKm = 2;
          break;
        case '2 - 5 km':
          _minDistanceKm = 2;
          _maxDistanceKm = 5;
          break;
        case '> 5 km':
          _minDistanceKm = 5;
          _maxDistanceKm = null;
          break;
        default:
          break;
      }
    });
    _applyFilters();
  }

  void _onRatingPicked(String value) {
    setState(() {
      _rating = value;
      switch (value) {
        case '4.5+':
          _minRating = 4.5;
          break;
        case '4.0+':
          _minRating = 4.0;
          break;
        case '3.5+':
          _minRating = 3.5;
          break;
        case '3.0+':
          _minRating = 3.0;
          break;
        default:
          _minRating = 0;
      }
    });
    _applyFilters();
  }

  String get _resultSubtitle {
    if (_position == null) {
      return 'Menampilkan venue berdasarkan pencarian dan filter.';
    }
    switch (_sort) {
      case 'Termurah':
        return 'Diurutkan dari harga termurah.';
      case 'Termahal':
        return 'Diurutkan dari harga termahal.';
      case 'Nama A-Z':
        return 'Diurutkan berdasarkan nama A-Z.';
      case 'Default':
        return 'Menampilkan venue berdasarkan pencarian dan filter.';
      case 'Terdekat':
      default:
        return 'Diurutkan berdasarkan jarak terdekat dari lokasimu.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final queryEmpty = _searchController.text.trim().isEmpty;

    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        title: Text('Daftar Venue'),
        backgroundColor: context.appColors.surface,
      ),
      body: ArenaRefreshIndicator(
        onRefresh: () async {
          await _detectLocation(userInitiated: false);
          await _loadVenues();
        },
        child: ListView(
          physics: AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.page,
            12,
            AppSpacing.page,
            24,
          ),
          children: [
            _buildSearchBar(),
            SizedBox(height: 14),
            _buildSportChips(),
            SizedBox(height: 12),
            _buildFilterRow(),
            if (_hasActiveFilters) ...[
              SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _resetFilters,
                  icon: Icon(Icons.close_rounded, size: 16),
                  label: Text('Reset filter'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.appColors.textSecondary,
                  ),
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
            if (queryEmpty &&
                _nearbyRecommendations.isNotEmpty &&
                !_hasActiveFilters) ...[
              SectionHeader(
                title: 'Rekomendasi Terdekat',
                subtitle: _position == null
                    ? 'Aktifkan lokasi untuk hasil yang lebih akurat.'
                    : 'Venue dekat dari lokasi kamu saat ini.',
                actionLabel: _position == null ? 'Aktifkan' : null,
                onAction: _position == null
                    ? () => _detectLocation(userInitiated: true)
                    : null,
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 204,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _nearbyRecommendations.length,
                  separatorBuilder: (_, _) => SizedBox(width: 12),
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
              SizedBox(height: 24),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    queryEmpty && !_hasActiveFilters
                        ? 'Semua Venue'
                        : 'Hasil Pencarian',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: context.appColors.textPrimary,
                    ),
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: context.appColors.lightGreen,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_results.length} venue',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 4),
            Text(
              _resultSubtitle,
              style: TextStyle(
                fontSize: 12.5,
                color: context.appColors.textSecondary,
              ),
            ),
            SizedBox(height: 14),
            if (_loadingVenues)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: HomeVenuesSkeleton(),
              )
            else if (_venuesError != null)
              AppSurfaceCard(
                child: Column(
                  children: [
                    Text(
                      _venuesError!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.appColors.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _loadVenues,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba lagi'),
                    ),
                  ],
                ),
              )
            else if (_results.isEmpty)
              AppEmptyState(
                icon: Icons.search_off_rounded,
                title: 'Venue tidak ditemukan',
                message: _hasDistanceFilter && _position == null
                    ? 'Aktifkan lokasi untuk menggunakan filter jarak, atau reset filter.'
                    : 'Coba kata kunci lain atau ubah filter pencarianmu.',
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
                  mainAxisExtent:
                      262 *
                      MediaQuery.textScalerOf(
                        context,
                      ).scale(1.0).clamp(1.0, 1.25),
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
        prefixIcon: Icon(
          Icons.search_rounded,
          color: context.appColors.textSecondary,
        ),
        suffixIcon: _searchController.text.isNotEmpty
            ? IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  color: context.appColors.textSecondary,
                ),
                onPressed: () {
                  _searchController.clear();
                  _onSearchChanged('');
                  _loadVenues();
                },
              )
            : IconButton(
                icon: Icon(
                  _loadingLocation
                      ? Icons.my_location_rounded
                      : Icons.my_location_rounded,
                  color: _position != null
                      ? AppColors.primary
                      : context.appColors.textSecondary,
                ),
                tooltip: 'Gunakan lokasi',
                onPressed: _loadingLocation
                    ? null
                    : () => _detectLocation(userInitiated: true),
              ),
      ),
    );
  }

  Widget _buildSportChips() {
    final sports = _sports;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: sports.length,
        separatorBuilder: (_, _) => SizedBox(width: 8),
        itemBuilder: (context, index) {
          final s = sports[index];
          final selected = _sport.toLowerCase() == s.toLowerCase();
          return ChoiceChip(
            label: Text(s == 'Semua' ? 'Semua' : s),
            selected: selected,
            onSelected: (_) {
              setState(() => _sport = s);
              _applyFilters();
            },
            selectedColor: context.appColors.lightGreen,
            labelStyle: TextStyle(
              color: selected
                  ? AppColors.primary
                  : context.appColors.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
            backgroundColor: context.appColors.surface,
            side: BorderSide(
              color: selected ? AppColors.primary : context.appColors.border,
            ),
            showCheckmark: false,
          );
        },
      ),
    );
  }

  Widget _buildFilterRow() {
    Widget pill(
      String label,
      String value,
      bool active,
      List<String> options,
      ValueChanged<String> onPick,
    ) {
      final sheetOptions = options.contains(value)
          ? options
          : [...options, value];
      return InkWell(
        onTap: () => _showFilterSheet(label, sheetOptions, value, onPick),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: active
                ? context.appColors.lightGreen
                : context.appColors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? AppColors.primary : context.appColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                active ? value : label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: active
                      ? AppColors.primary
                      : context.appColors.textPrimary,
                ),
              ),
              SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: active
                    ? AppColors.primary
                    : context.appColors.textSecondary,
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          pill('Harga', _price, _hasPriceFilter, _priceOptions, _onPricePicked),
          SizedBox(width: 8),
          pill(
            'Jarak',
            _distance,
            _hasDistanceFilter,
            _distanceOptions,
            _onDistancePicked,
          ),
          SizedBox(width: 8),
          pill(
            'Rating',
            _rating,
            _minRating > 0,
            _ratingOptions,
            _onRatingPicked,
          ),
          SizedBox(width: 8),
          pill('Indoor/Outdoor', _area, _area != 'Semua Tipe', _areaOptions, (
            v,
          ) {
            setState(() => _area = v);
            _applyFilters();
          }),
          SizedBox(width: 8),
          pill('Urutkan', _sort, _sort != 'Terdekat', _sortOptions, (v) {
            setState(() => _sort = v);
            _applyFilters();
          }),
        ],
      ),
    );
  }

  void _showFilterSheet(
    String title,
    List<String> options,
    String current,
    ValueChanged<String> onPick,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: context.appColors.border,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              SizedBox(height: 14),
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: context.appColors.textPrimary,
                ),
              ),
              SizedBox(height: 10),
              RadioGroup<String>(
                groupValue: current,
                onChanged: (v) {
                  if (v == null) return;
                  Navigator.pop(ctx);
                  onPick(v);
                },
                child: Column(
                  children: options
                      .map(
                        (o) => RadioListTile<String>(
                          value: o,
                          activeColor: AppColors.primary,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            o,
                            style: TextStyle(
                              fontSize: 14,
                              color: context.appColors.textPrimary,
                            ),
                          ),
                        ),
                      )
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
          final hasRating = venue.rating > 0;
          final ratingText = hasRating ? venue.rating.toStringAsFixed(1) : 'Baru';
          return Marker(
            point: point,
            width: 68,
            height: 64,
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              onTap: () => _openVenue(venue),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: context.appColors.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: hasRating
                            ? const Color(0xFFF59E0B)
                            : context.appColors.border,
                        width: 1,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x22000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star_rounded,
                          size: 11,
                          color: hasRating
                              ? const Color(0xFFF59E0B)
                              : context.appColors.textSecondary,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          ratingText,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: context.appColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: context.appColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.primary, width: 2),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x22000000),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.location_on,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          );
        })
        .toList();

    return AppSurfaceCard(
      padding: EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Peta Venue di Sekitarmu',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.appColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: context.appColors.lightGreen,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${venueMarkers.length} venue',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 4),
          Text(
            venueMarkers.isEmpty
                ? 'Lokasi aktif, tapi belum ada venue dengan koordinat pada hasil ini.'
                : 'Ketuk pin hijau untuk membuka detail venue.',
            style: TextStyle(
              fontSize: 12,
              color: context.appColors.textSecondary,
            ),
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
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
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
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.my_location,
                            color: Colors.white,
                            size: 20,
                          ),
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
            Expanded(
              child: Text(
                'Riwayat Pencarian',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.appColors.textPrimary,
                ),
              ),
            ),
            TextButton(
              onPressed: _clearHistory,
              child: Text(
                'Hapus',
                style: TextStyle(color: context.appColors.textSecondary),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _history
              .map(
                (h) => ActionChip(
                  avatar: Icon(
                    Icons.history_rounded,
                    size: 16,
                    color: context.appColors.textSecondary,
                  ),
                  label: Text(h),
                  onPressed: () => _applyHistory(h),
                  backgroundColor: context.appColors.surface,
                  side: BorderSide(color: context.appColors.border),
                  labelStyle: TextStyle(
                    color: context.appColors.textPrimary,
                    fontSize: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  void _openVenue(FieldModel venue) {
    _saveHistory(_searchController.text.trim());
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DetailScreen(field: venue)),
    );
  }
}
