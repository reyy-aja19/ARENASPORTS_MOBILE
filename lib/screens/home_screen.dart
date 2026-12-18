import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/field_model.dart';
import '../models/match_model.dart';
import '../models/notification_model.dart';
import '../models/popup_banner_model.dart';
import '../models/promo_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/push_notification_service.dart';
import '../services/match_api.dart';
import '../services/session_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_network_image.dart';
import '../widgets/app_ui.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/points_category_card.dart';
import '../widgets/promo_popup_dialog.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/user_avatar.dart';
import '../widgets/venue_card.dart';
import 'detail_screen.dart';
import 'match_detail_screen.dart';
import 'nearby_venues_screen.dart';
import 'notification_screen.dart';
import 'promo_detail_screen.dart';
import 'promo_list_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onProfileTap;
  final VoidCallback? onRewardsTap;

  const HomeScreen({super.key, this.onProfileTap, this.onRewardsTap});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const List<String> _homeCarouselAssets = [
    'assets/images/carousel/venue1.jpg',
    'assets/images/carousel/venue2.jpg',
    'assets/images/carousel/venue3.jpg',
  ];
  static const List<(String badge, String title, String subtitle)>
  _fallbackBannerCopy = [
    (
      'Promo Spesial',
      'Booking Lapangan\nLebih Mudah!',
      'Main lebih seru, harga lebih hemat',
    ),
    (
      'Main Bareng',
      'Temukan Venue Terbaik\nDi Sekitarmu',
      'Cek jadwal real-time tanpa ribet',
    ),
    (
      'Arena Rewards',
      'Kumpulkan Poin Setiap\nKali Booking!',
      'Tukar poin dengan voucher diskon',
    ),
  ];
  static const String _defaultSort = 'default';
  static const String _prefSortKey = 'home_sort_by';
  static const String _prefCategoryKey = 'home_selected_category';
  static const String _prefSearchKey = 'home_search_query';
  static const int _recommendationLimit = 5;

  List<FieldModel> allFields = [];
  List<FieldModel> filteredFields = [];
  List<FieldModel> recommendedVenues = [];
  List<PromoModel> _promos = const [];
  String selectedCategory = 'Semua';
  String searchQuery = '';
  String _sortBy = _defaultSort;
  double _minPrice = 0;
  double _maxPrice = 500000;
  double _maxDistanceKm = 25;
  double _minRating = 0;
  Timer? _searchDebounce;
  final TextEditingController _searchController = TextEditingController();
  final PageController _carouselController = PageController(
    viewportFraction: 0.92,
  );
  int _carouselIndex = 0;
  Timer? _carouselTimer;
  Position? userPosition;
  String? userLocationName;
  String? locationError;
  bool isLoadingLocation = true;
  bool isLoadingVenues = true;
  String? venuesError;
  int userPoints = 0;
  String _userName = '';
  String? _userPhotoUrl;
  bool _isLoggedIn = false;

  late Future<List<NotificationModel>> futureNotifications;

  @override
  void initState() {
    super.initState();
    futureNotifications = _loadNotifications();
    _bootstrap();
    SessionService.dataRevision.addListener(_onSessionChanged);
    _startCarouselAutoPlay();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPopupBanners();
    });
  }

  Future<void> _bootstrap() async {
    await _restoreFilters();
    if (!mounted) return;
    await _loadLoginState();
    await _loadUserName();
    await _loadVenues();
    await _loadCurrentLocation();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _carouselTimer?.cancel();
    _carouselController.dispose();
    SessionService.dataRevision.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (mounted) {
      _loadLoginState();
      _loadPoints();
      _loadUserName();
    }
  }

  Future<void> _loadLoginState() async {
    final loggedIn = await SessionService.isLoggedIn();
    if (!mounted) return;
    setState(() {
      _isLoggedIn = loggedIn;
      _applyRecommendations();
    });
  }

  Future<void> _loadVenues() async {
    if (mounted) {
      setState(() {
        isLoadingVenues = true;
        venuesError = null;
      });
    }
    try {
      final position = userPosition;
      final venuesFuture = ApiService.instance.venues(
        query: searchQuery,
        lat: position?.latitude,
        lng: position?.longitude,
      );
      final homeFuture = ApiService.instance.home(
        lat: position?.latitude,
        lng: position?.longitude,
      );
      final promosFuture = ApiService.instance.promos(perPage: 20);
      final venues = await venuesFuture;
      HomeData? home;
      PromoListData? promoData;
      try {
        home = await homeFuture;
      } catch (_) {
        home = null;
      }
      try {
        promoData = await promosFuture;
      } catch (_) {
        promoData = null;
      }
      final resolvedPromos = (promoData?.promos.isNotEmpty ?? false)
          ? promoData!.promos
          : (home?.promos ?? const <PromoModel>[]);
      if (!mounted) return;
      setState(() {
        allFields = venues;
        _promos = resolvedPromos;
        isLoadingVenues = false;
        _carouselIndex = 0;
        _applyFilters();
      });
      _startCarouselAutoPlay();
      await _loadPoints();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        isLoadingVenues = false;
        venuesError = e.message;
      });
    }
  }

  Future<void> _loadPoints() async {
    final points = await SessionService.points();
    if (!mounted) return;
    setState(() => userPoints = points);
  }

  Future<void> _loadUserName() async {
    final user = await SessionService.currentUser();
    if (!mounted) return;
    final name = (user?['name'] ?? '').toString().trim();
    final photo = (user?['profile_photo_url'] ?? user?['avatar'] ?? '')
        .toString()
        .trim();
    setState(() {
      _userName = name;
      _userPhotoUrl = photo.isEmpty ? null : photo;
    });
  }

  Future<void> _restoreFilters() async {
    final prefs = await SharedPreferences.getInstance();
    final sort = prefs.getString(_prefSortKey);
    final category = prefs.getString(_prefCategoryKey);
    final query = prefs.getString(_prefSearchKey);
    if (!mounted) return;
    setState(() {
      if (sort != null &&
          const [
            'default',
            'nearest',
            'cheapest',
            'expensive',
            'name',
          ].contains(sort)) {
        _sortBy = sort;
      }
      if (category != null && category.isNotEmpty) {
        selectedCategory = category;
      }
      if (query != null) {
        searchQuery = query;
        _searchController.text = query;
        _searchController.selection = TextSelection.collapsed(
          offset: _searchController.text.length,
        );
      }
      if (allFields.isNotEmpty) _applyFilters();
    });
  }

  Future<void> _persistFilters() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefSortKey, _sortBy);
    await prefs.setString(_prefCategoryKey, selectedCategory);
    await prefs.setString(_prefSearchKey, searchQuery);
  }

  Future<List<NotificationModel>> _loadNotifications() async {
    final userId = await SessionService.userId();
    if (userId == null) return const [];
    await PushNotificationService.registerTokenIfPossible();
    try {
      final page = await ApiService.instance.notifications(perPage: 20);
      return page.notifications;
    } on ApiException {
      return const [];
    }
  }

  Future<void> _loadCurrentLocation({bool userInitiated = false}) async {
    setState(() {
      isLoadingLocation = true;
      locationError = null;
    });

    try {
      final position = await LocationService.currentPosition();
      if (!mounted) return;

      setState(() {
        userPosition = position;
        userLocationName = null;
        isLoadingLocation = false;
        _applyFilters();
      });

      unawaited(_loadVenues());
      unawaited(_resolveLocationName(position));
    } on LocationException catch (e) {
      _setLocationError(e.message);
      if (userInitiated) {
        await _promptEnableLocation(e.message);
      }
    }
  }

  Future<void> _resolveLocationName(Position position) async {
    final name = await LocationService.describe(position);
    if (!mounted) return;
    setState(() => userLocationName = name);
  }

  void _setLocationError(String message) {
    if (!mounted) return;
    setState(() {
      isLoadingLocation = false;
      locationError = message;
    });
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

  double? _distanceTo(FieldModel field) {
    if (field.distanceKm != null) return field.distanceKm! * 1000;
    final position = userPosition;
    final latitude = field.latitude;
    final longitude = field.longitude;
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
    );
  }

  int _priceValue(FieldModel field) => field.price;

  List<String> get _backendSports {
    final seen = <String>{};
    final result = <String>[];
    for (final field in allFields) {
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

  void _applyFilters() {
    final query = searchQuery.toLowerCase().trim();
    final fields = allFields.where((field) {
      final sports = field.sports.map((s) => s.toLowerCase()).toList();
      final matchesCategory =
          selectedCategory == 'Semua' ||
          sports.contains(selectedCategory.toLowerCase()) ||
          field.type.toLowerCase().contains(selectedCategory.toLowerCase());
      final haystack =
          '${field.name} ${field.city ?? ''} ${field.address ?? ''}'
              .toLowerCase();
      final matchesQuery = query.isEmpty || haystack.contains(query);

      final price = field.cheapestCourtPrice;
      final matchesPrice = price <= 0
          ? true
          : (price >= _minPrice && price <= _maxPrice);

      final dist = _distanceTo(field);
      final matchesDistance = dist == null || dist <= _maxDistanceKm * 1000;

      final rating = field.rating;
      final matchesRating = _minRating <= 0 || rating >= _minRating;

      return matchesCategory &&
          matchesQuery &&
          matchesPrice &&
          matchesDistance &&
          matchesRating;
    }).toList();

    if (_sortBy != 'default') {
      fields.sort((a, b) {
        int compareDistance() {
          final da = _distanceTo(a);
          final db = _distanceTo(b);
          if (da == null && db == null) return 0;
          if (da == null) return 1;
          if (db == null) return -1;
          return da.compareTo(db);
        }

        int compareName() =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase());

        switch (_sortBy) {
          case 'default':
            return 0;
          case 'cheapest':
            final cmp = _priceValue(a).compareTo(_priceValue(b));
            return cmp != 0 ? cmp : compareDistance();
          case 'expensive':
            final cmp = _priceValue(b).compareTo(_priceValue(a));
            return cmp != 0 ? cmp : compareDistance();
          case 'name':
            final cmp = compareName();
            return cmp != 0 ? cmp : compareDistance();
          case 'nearest':
          default:
            final cmp = compareDistance();
            if (cmp != 0) return cmp;
            final nameCmp = compareName();
            return nameCmp != 0
                ? nameCmp
                : _priceValue(a).compareTo(_priceValue(b));
        }
      });
    }

    filteredFields = fields;
    _applyRecommendations();
  }

  void _applyRecommendations() {
    final category = selectedCategory.toLowerCase();
    final candidates = allFields.where((field) {
      final sports = field.sports.map((s) => s.toLowerCase()).toList();
      final matchesCategory =
          category == 'semua' ||
          sports.contains(category) ||
          field.type.toLowerCase().contains(category);
      return matchesCategory && field.isOperational;
    }).toList();

    const minTrustedReviews = 3;

    int comparePopularity(FieldModel a, FieldModel b) {
      final cmpReviews = b.reviewCount.compareTo(a.reviewCount);
      if (cmpReviews != 0) return cmpReviews;
      final aTrusted = a.reviewCount >= minTrustedReviews;
      final bTrusted = b.reviewCount >= minTrustedReviews;
      final aRating = aTrusted ? a.rating : -1;
      final bRating = bTrusted ? b.rating : -1;
      return bRating.compareTo(aRating);
    }

    candidates.sort((a, b) {
      final aTrusted = a.reviewCount >= minTrustedReviews;
      final bTrusted = b.reviewCount >= minTrustedReviews;

      if (!_isLoggedIn) {
        final cmpPopular = comparePopularity(a, b);
        if (cmpPopular != 0) return cmpPopular;
      } else {
        if (aTrusted && bTrusted) {
          final cmpRating = b.rating.compareTo(a.rating);
          if (cmpRating != 0) return cmpRating;
          final cmpReviews = b.reviewCount.compareTo(a.reviewCount);
          if (cmpReviews != 0) return cmpReviews;
        } else if (aTrusted != bTrusted) {
          final trustedRating = aTrusted ? a.rating : b.rating;
          final trustedIsA = aTrusted;
          if (trustedRating >= 4.0) {
            return trustedIsA ? -1 : 1;
          }
          if (trustedRating < 3.0) {
            return trustedIsA ? 1 : -1;
          }
          final cmpPopular = comparePopularity(a, b);
          if (cmpPopular != 0) return cmpPopular;
        } else {
          final cmpPopular = comparePopularity(a, b);
          if (cmpPopular != 0) return cmpPopular;
        }
      }

      final da = _distanceTo(a);
      final db = _distanceTo(b);
      if (da != null && db != null) {
        final cmpDist = da.compareTo(db);
        if (cmpDist != 0) return cmpDist;
      } else if (da != null) {
        return -1;
      } else if (db != null) {
        return 1;
      }

      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    recommendedVenues = candidates.take(_recommendationLimit).toList();
  }

  void _openNearbyVenues() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NearbyVenuesScreen(
          initialQuery: searchQuery.trim().isEmpty ? null : searchQuery.trim(),
          initialSport: selectedCategory,
          initialMinPrice: _minPrice,
          initialMaxPrice: _maxPrice,
          initialMaxDistanceKm: _maxDistanceKm != 25 ? _maxDistanceKm : null,
          initialMinRating: _minRating,
          initialSort: _sortBy,
        ),
      ),
    );
  }

  void _openPromos() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PromoListScreen()),
    );
  }

  Future<void> _checkPopupBanners() async {
    try {
      final banners = await ApiService.instance.popupBanners();
      if (!mounted || banners.isEmpty) return;

      final selected = await PromoPopupDialog.show(context, banners);
      if (!mounted || selected == null) return;

      await _openPopupBannerDetail(selected);
    } catch (_) {
      // Silent: pop-up tidak boleh mengganggu Home Screen.
    }
  }

  Future<void> _openPopupBannerDetail(PopupBanner banner) async {
    try {
      if (banner.isPromo) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PromoDetailScreen(promoId: banner.targetId),
          ),
        );
        return;
      }

      if (banner.isEvent) {
        final matches = await MatchApi.fetchMatches();
        MatchModel? found;
        for (final item in matches) {
          if (item.id == banner.targetId && item.eventType == 'tournament') {
            found = item;
            break;
          }
        }
        if (!mounted || found == null) return;
        final match = found;
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => MatchDetailScreen(match: match)),
        );
      }
    } catch (_) {
      // Silent: navigasi gagal tidak memunculkan error pop-up.
    }
  }

  int get _carouselSlideCount =>
      _promos.isNotEmpty ? _promos.length : _homeCarouselAssets.length;

  void _startCarouselAutoPlay() {
    _carouselTimer?.cancel();
    if (!mounted || _carouselSlideCount < 2) return;
    _carouselTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_carouselController.hasClients) return;
      final total = _carouselSlideCount;
      if (total < 2) return;
      final next = (_carouselIndex + 1) % total;
      _carouselController.animateToPage(
        next,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  String _sortLabel() {
    switch (_sortBy) {
      case 'default':
        return 'Daftar Venue';
      case 'cheapest':
        return 'Venue Termurah';
      case 'expensive':
        return 'Venue Termahal';
      case 'name':
        return 'Venue A-Z';
      case 'nearest':
      default:
        return userPosition == null ? 'Venue Terdekat' : 'Venue Terdekat';
    }
  }

  bool get _hasCustomSort => _sortBy != _defaultSort;

  bool get _hasAdvancedFilters =>
      selectedCategory != 'Semua' ||
      _minPrice > 0 ||
      _maxPrice < 500000 ||
      _maxDistanceKm < 25 ||
      _minRating > 0;

  bool get _hasActiveFilters => _hasCustomSort || _hasAdvancedFilters;

  void _openFilterSheet() {
    var tempCategory = selectedCategory;
    var tempMinPrice = _minPrice;
    var tempMaxPrice = _maxPrice;
    var tempMaxDistance = _maxDistanceKm;
    var tempMinRating = _minRating;
    var tempSort = _sortBy;
    final categories = ['Semua', ..._backendSports];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              ),
              decoration: BoxDecoration(
                color: context.appColors.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Row(
                      children: [
                        const Text(
                          'Filter & Urutkan',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => setModalState(() {
                            tempCategory = 'Semua';
                            tempMinPrice = 0;
                            tempMaxPrice = 500000;
                            tempMaxDistance = 25;
                            tempMinRating = 0;
                            tempSort = _defaultSort;
                          }),
                          child: const Text(
                            'Reset',
                            style: TextStyle(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 20),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Urutkan',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final option in const [
                                ('default', 'Default'),
                                ('nearest', 'Terdekat'),
                                ('cheapest', 'Termurah'),
                                ('expensive', 'Termahal'),
                                ('name', 'Nama A-Z'),
                              ])
                                _buildSheetChip(
                                  option.$2,
                                  tempSort == option.$1,
                                  () =>
                                      setModalState(() => tempSort = option.$1),
                                ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Kategori Olahraga',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final c in categories)
                                _buildSheetChip(
                                  c,
                                  tempCategory.toLowerCase() == c.toLowerCase(),
                                  () => setModalState(() => tempCategory = c),
                                ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              const Text(
                                'Rentang Harga',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                'Rp ${tempMinPrice.toInt()} - Rp ${tempMaxPrice.toInt()}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.appColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          RangeSlider(
                            values: RangeValues(tempMinPrice, tempMaxPrice),
                            min: 0,
                            max: 500000,
                            divisions: 50,
                            activeColor: AppColors.primary,
                            inactiveColor: const Color(0xFFDDE8E2),
                            labels: RangeLabels(
                              'Rp ${tempMinPrice.toInt()}',
                              'Rp ${tempMaxPrice.toInt()}',
                            ),
                            onChanged: (v) => setModalState(() {
                              tempMinPrice = v.start;
                              tempMaxPrice = v.end;
                            }),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Text(
                                'Jarak Maksimal',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${tempMaxDistance.toInt()} km',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.appColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: tempMaxDistance,
                            min: 1,
                            max: 50,
                            divisions: 49,
                            activeColor: AppColors.primary,
                            inactiveColor: const Color(0xFFDDE8E2),
                            label: '${tempMaxDistance.toInt()} km',
                            onChanged: (v) =>
                                setModalState(() => tempMaxDistance = v),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Rating Minimal',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _buildSheetChip(
                                'Semua',
                                tempMinRating == 0,
                                () => setModalState(() => tempMinRating = 0),
                              ),
                              for (final r in [4.5, 4.0, 3.5, 3.0])
                                _buildSheetChip(
                                  '$r+',
                                  tempMinRating == r,
                                  () => setModalState(() => tempMinRating = r),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      8,
                      20,
                      MediaQuery.of(ctx).padding.bottom + 16,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () {
                          setState(() {
                            selectedCategory = tempCategory;
                            _minPrice = tempMinPrice;
                            _maxPrice = tempMaxPrice;
                            _maxDistanceKm = tempMaxDistance;
                            _minRating = tempMinRating;
                            _sortBy = tempSort;
                            _applyFilters();
                          });
                          _persistFilters();
                          Navigator.pop(ctx);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Terapkan',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSheetChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : context.appColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.primary : const Color(0xFFDDE8E2),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : context.appColors.textPrimary,
          ),
        ),
      ),
    );
  }

  String _sortSubtitle() {
    switch (_sortBy) {
      case 'default':
        return 'Temukan lapangan favoritmu';
      case 'cheapest':
        return 'Diurutkan dari harga terendah';
      case 'expensive':
        return 'Diurutkan dari harga tertinggi';
      case 'name':
        return 'Diurutkan berdasarkan nama A-Z';
      case 'nearest':
      default:
        return userPosition == null
            ? 'Aktifkan lokasi untuk urutan terdekat'
            : 'Diurutkan dari lokasimu saat ini';
    }
  }

  Widget _buildPromoCarousel() {
    final useApiPromos = _promos.isNotEmpty;
    final count = _carouselSlideCount;

    return Column(
      children: [
        SizedBox(
          height: 184,
          child: PageView.builder(
            controller: _carouselController,
            itemCount: count,
            onPageChanged: (index) {
              if (!mounted) return;
              setState(() => _carouselIndex = index);
            },
            itemBuilder: (context, index) {
              final promo = useApiPromos ? _promos[index] : null;
              final fallbackAsset =
                  _homeCarouselAssets[index % _homeCarouselAssets.length];
              final fallbackCopy =
                  _fallbackBannerCopy[index % _fallbackBannerCopy.length];

              final badgeText = promo != null
                  ? (promo.valueLabel ?? promo.typeLabel ?? 'Promo Spesial')
                  : fallbackCopy.$1;
              final titleText = promo != null ? promo.name : fallbackCopy.$2;
              final subtitleText = promo != null
                  ? '${promo.scopeLabel} - ${promo.periodLabel ?? 'Berlaku sekarang'}'
                  : fallbackCopy.$3;
              final ctaText = promo != null ? 'Lihat Promo' : 'Cari Venue';

              void onTapSlide() {
                if (promo != null) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PromoDetailScreen(
                        promoId: promo.id,
                        initialPromo: promo,
                      ),
                    ),
                  );
                } else {
                  _openNearbyVenues();
                }
              }

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Material(
                  color: AppColors.darkGreen,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTapSlide,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (promo?.bannerUrl != null)
                          AppNetworkImage(
                            promo!.bannerUrl,
                            fit: BoxFit.cover,
                            fallbackIcon: Icons.local_offer_rounded,
                          )
                        else
                          Image.asset(
                            fallbackAsset,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                Container(color: AppColors.darkGreen),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                const Color(0xFF062C1D).withValues(alpha: 0.90),
                                const Color(0xFF062C1D).withValues(alpha: 0.58),
                                const Color(0xFF062C1D).withValues(alpha: 0.25),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.secondary.withValues(
                                    alpha: 0.90,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 15,
                                      height: 15,
                                      decoration: const BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.percent_rounded,
                                        size: 10,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        badgeText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Text(
                                      titleText,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        height: 1.2,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitleText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.86,
                                        ),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      ctaText,
                                      style: const TextStyle(
                                        color: AppColors.primary,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 14,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(count, (index) {
            final active = index == _carouselIndex;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: active ? 22 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: active ? AppColors.primary : Color(0xFFD0DBD4),
                borderRadius: BorderRadius.circular(999),
              ),
            );
          }),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dataFields = filteredFields;
    final recommendedVenues =
        allFields.where((f) => f.rating > 0 || f.isOperational).toList()
          ..sort((a, b) {
            final ar = a.rating.compareTo(b.rating);
            if (ar != 0) return -ar;
            return a.name.compareTo(b.name);
          });
    final topRecommended = recommendedVenues.take(10).toList();
    final showRecommended =
        searchQuery.trim().isEmpty && topRecommended.isNotEmpty;

    return Scaffold(
      backgroundColor: context.appColors.background,
      body: ArenaRefreshIndicator(
        onRefresh: () async {
          await _loadVenues();
          await _loadUserName();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: const SectionHeader(title: 'Kategori Olahraga'),
              ),
              const SizedBox(height: 12),
              PointsCategoryCard(
                points: userPoints,
                selectedCategory: selectedCategory,
                availableSports: _backendSports,
                onCategoryChanged: (category) {
                  setState(() {
                    selectedCategory = category;
                    _carouselIndex = 0;
                    _applyFilters();
                  });
                  _persistFilters();
                  if (_carouselController.hasClients) {
                    _carouselController.jumpToPage(0);
                  }
                  _startCarouselAutoPlay();
                },
              ),
              const SizedBox(height: 22),
              if (isLoadingVenues)
                const HomeVenuesSkeleton()
              else if (venuesError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                    vertical: 12,
                  ),
                  child: AppErrorState(
                    title: 'Gagal Memuat Venue',
                    message: venuesError!,
                    onRetry: _loadVenues,
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                  ),
                  child: SectionHeader(
                    title: 'Promo Untuk Kamu',
                    subtitle: 'Penawaran spesial dari venue pilihan.',
                    actionLabel: _promos.isNotEmpty ? 'Lihat semua' : null,
                    onAction: _promos.isNotEmpty ? _openPromos : null,
                  ),
                ),
                const SizedBox(height: 12),
                _buildPromoCarousel(),
                const SizedBox(height: 22),
                if (showRecommended) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.page,
                    ),
                    child: SectionHeader(
                      title: 'Rekomendasi Venue',
                      subtitle:
                          'Pilihan terbaik berdasarkan rating & lokasimu.',
                      actionLabel: 'Lihat semua',
                      onAction: _openNearbyVenues,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 228,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.page,
                      ),
                      itemCount: topRecommended.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final field = topRecommended[index];
                        return SizedBox(
                          width: 170,
                          child: VenueCard(
                            field: field,
                            distanceMeters: _distanceTo(field),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DetailScreen(field: field),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                  ),
                  child: SectionHeader(
                    title: _sortLabel(),
                    subtitle: _sortSubtitle(),
                    actionLabel: 'Lihat semua',
                    onAction: _openNearbyVenues,
                  ),
                ),
                const SizedBox(height: 12),
                if (dataFields.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.page,
                    ),
                    child: AppEmptyState(
                      icon: Icons.search_off_rounded,
                      title: 'Venue tidak ditemukan',
                      message:
                          'Coba ubah kata kunci, kategori olahraga, atau urutan pencarian.',
                      actionLabel: selectedCategory != 'Semua'
                          ? 'Reset Filter'
                          : null,
                      onAction: selectedCategory != 'Semua'
                          ? () {
                              setState(() {
                                selectedCategory = 'Semua';
                                _applyFilters();
                              });
                              _persistFilters();
                            }
                          : null,
                    ),
                  )
                else
                  _buildVenueList(context, dataFields),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVenueList(BuildContext context, List<FieldModel> fields) {
    final textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 1.25);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: fields.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: 224 * textScale,
        ),
        itemBuilder: (context, index) {
          final field = fields[index];
          return VenueCard(
            field: field,
            distanceMeters: _distanceTo(field),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => DetailScreen(field: field)),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader() {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        bottomLeft: Radius.circular(28),
        bottomRight: Radius.circular(28),
      ),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.primary, AppColors.darkGreen],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -36,
              top: -28,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
            ),
            Positioned(
              left: -48,
              bottom: -44,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.05),
                ),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _userName.isNotEmpty
                                    ? 'Hai, $_userName'
                                    : 'Hai, siap main?',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.appColors.surface,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 21,
                                  height: 1.2,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 5),
                              InkWell(
                                onTap: isLoadingLocation
                                    ? null
                                    : () => _loadCurrentLocation(
                                        userInitiated: true,
                                      ),
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isLoadingLocation)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: SizedBox(
                                            width: 12,
                                            height: 12,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: context.appColors.surface,
                                            ),
                                          ),
                                        )
                                      else
                                        const Padding(
                                          padding: EdgeInsets.only(right: 4),
                                          child: Icon(
                                            Icons.location_on_rounded,
                                            size: 14,
                                            color: Colors.white70,
                                          ),
                                        ),
                                      Flexible(
                                        child: Text(
                                          userPosition == null
                                              ? (isLoadingLocation
                                                    ? 'Mendeteksi lokasi...'
                                                    : 'Aktifkan lokasi terdekat')
                                              : (userLocationName ??
                                                    'Lokasi terdeteksi'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 16,
                                        color: Colors.white70,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        FutureBuilder<List<NotificationModel>>(
                          future: futureNotifications,
                          builder: (context, snapshot) {
                            final count =
                                snapshot.data?.where((n) => !n.isRead).length ??
                                0;
                            return Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(13),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.18,
                                      ),
                                    ),
                                  ),
                                  child: IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: Icon(
                                      Icons.notifications_none_rounded,
                                      color: context.appColors.surface,
                                      size: 22,
                                    ),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const NotificationScreen(),
                                        ),
                                      ).then((_) {
                                        if (mounted) {
                                          setState(() {
                                            futureNotifications =
                                                _loadNotifications();
                                          });
                                        }
                                      });
                                    },
                                  ),
                                ),
                                if (count > 0)
                                  Positioned(
                                    right: -3,
                                    top: -3,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minWidth: 18,
                                        minHeight: 18,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: AppColors.error,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.primary,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Text(
                                        count > 99 ? '99+' : '$count',
                                        style: TextStyle(
                                          color: context.appColors.surface,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        SizedBox(width: 10),
                        UserAvatar(
                          url: _userPhotoUrl,
                          radius: 21,
                          name: _userName,
                          onTap: widget.onProfileTap,
                          backgroundColor: context.appColors.lightGreen,
                          foregroundColor: AppColors.primary,
                          borderColor: Colors.white.withValues(alpha: 0.45),
                          borderWidth: 1.5,
                        ),
                      ],
                    ),
                    SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Material(
                            color: context.appColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: _openNearbyVenues,
                              child: Container(
                                height: 48,
                                padding: EdgeInsets.symmetric(horizontal: 14),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.search_rounded,
                                      color: context.appColors.textSecondary,
                                      size: 21,
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        searchQuery.trim().isEmpty
                                            ? 'Cari venue, lokasi, atau olahraga...'
                                            : searchQuery,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: searchQuery.trim().isEmpty
                                              ? context.appColors.textSecondary
                                              : context.appColors.textPrimary,
                                          fontSize: 13.5,
                                          fontWeight: searchQuery.trim().isEmpty
                                              ? FontWeight.w400
                                              : FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: _openFilterSheet,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Icon(
                                  Icons.tune_rounded,
                                  color: context.appColors.surface,
                                  size: 22,
                                ),
                              ),
                              if (_hasActiveFilters)
                                Positioned(
                                  right: -2,
                                  top: -2,
                                  child: Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: AppColors.warning,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.primary,
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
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
}
