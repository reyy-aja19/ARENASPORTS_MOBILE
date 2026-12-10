import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'detail_screen.dart';
import '../models/field_model.dart';
import '../models/notification_model.dart';
import '../models/promo_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/push_notification_service.dart';
import '../services/session_service.dart';
import '../widgets/points_category_card.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/user_avatar.dart';
import '../widgets/venue_card.dart';
import '../widgets/app_network_image.dart';
import 'nearby_venues_screen.dart';
import 'notification_screen.dart';
import 'promo_detail_screen.dart';
import 'promo_list_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onProfileTap;
  const HomeScreen({super.key, this.onProfileTap});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const List<String> _homeCarouselAssets = [
    'assets/images/carousel/venue1.jpg',
    'assets/images/carousel/venue2.jpg',
    'assets/images/carousel/venue3.jpg',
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
  String selectedCategory = "Semua";
  String searchQuery = '';
  String _sortBy = _defaultSort;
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
      final venues = await venuesFuture;
      HomeData? home;
      try {
        home = await homeFuture;
      } catch (_) {
        home = null;
      }
      if (!mounted) return;
      setState(() {
        allFields = venues;
        if (home != null) _promos = home.promos;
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
    // Pastikan token FCM perangkat ini terdaftar ke backend.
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

      // Tampilkan posisi segera; nama daerah dimuat terpisah agar indikator
      // lokasi tidak berputar menunggu proses geocoding.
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
      return matchesCategory && matchesQuery;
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
            // Urutan bawaan dari backend (daftar venue default).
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
          // Venue tanpa ulasan tidak diperlakukan sebagai rating 0 terburuk.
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

  String _recommendationReason(FieldModel field) {
    final distance = _distanceTo(field);
    final trusted = field.reviewCount >= 3 && field.rating > 0;
    if (distance != null && distance <= 3000) {
      final km = (distance / 1000).toStringAsFixed(distance < 1000 ? 1 : 1);
      return 'Terdekat dari lokasimu (sekitar $km km)';
    }
    if (trusted && field.rating >= 4.5) {
      return 'Rating tinggi ${field.rating.toStringAsFixed(1)} (${field.reviewCount} ulasan)';
    }
    if (field.reviewCount >= 5) {
      return 'Populer - ${field.reviewCount} ulasan pengguna';
    }
    if (selectedCategory != 'Semua') {
      return 'Cocok untuk olahraga $selectedCategory';
    }
    if (field.sports.isNotEmpty) {
      return 'Cocok untuk ${field.sports.first}';
    }
    if (distance != null) {
      final km = (distance / 1000).toStringAsFixed(1);
      return 'Dekat dari lokasimu (sekitar $km km)';
    }
    return 'Pilihan populer di ArenaSports';
  }

  void _openNearbyVenues() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NearbyVenuesScreen()),
    );
  }

  void _startCarouselAutoPlay() {
    _carouselTimer?.cancel();
    if (!mounted || _homeCarouselAssets.length < 2) return;
    _carouselTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_carouselController.hasClients) return;
      final next = (_carouselIndex + 1) % _homeCarouselAssets.length;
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
        return userPosition == null
            ? 'Venue Terdekat (butuh lokasi)'
            : 'Venue Terdekat';
    }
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
        return 'Diurutkan berdasarkan nama';
      case 'nearest':
      default:
        return userPosition == null
            ? 'Aktifkan lokasi untuk melihat urutan terdekat'
            : 'Diurutkan dari lokasi kamu';
    }
  }

  void _resetSortToDefault() {
    setState(() {
      _sortBy = _defaultSort;
      _applyFilters();
    });
    _persistFilters();
  }

  Future<void> _handleSortSelected(String value) async {
    setState(() {
      _sortBy = value;
      _applyFilters();
    });
    await _persistFilters();
    if (value == 'nearest' && userPosition == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Lokasi diperlukan untuk menampilkan venue terdekat. Aktifkan GPS/lokasi perangkat.',
          ),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Nyalakan',
            onPressed: () => _loadCurrentLocation(userInitiated: true),
          ),
        ),
      );
      // also open prompt when possible
      _loadCurrentLocation(userInitiated: true);
    }
  }

  Widget _buildVenueCarousel() {
    final items = _homeCarouselAssets;
    return Column(
      children: [
        SizedBox(
          height: 190,
          child: PageView.builder(
            controller: _carouselController,
            itemCount: items.length,
            onPageChanged: (index) {
              if (!mounted) return;
              setState(() => _carouselIndex = index);
            },
            itemBuilder: (context, index) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        items[index],
                        fit: BoxFit.cover,
                        errorBuilder: (_, error, stackTrace) => Container(
                          color: const Color(0xFFE5E7EB),
                          child: const Icon(
                            Icons.image_not_supported_outlined,
                            color: Color(0xFF9CA3AF),
                            size: 40,
                          ),
                        ),
                      ),
                      DecoratedBox(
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
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(items.length, (index) {
            final active = index == _carouselIndex;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: active ? 18 : 7,
              height: 7,
              decoration: BoxDecoration(
                color: active ? const Color(0xFF00A32A) : Colors.grey.shade300,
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

    return Scaffold(
      backgroundColor: const Color(0xFFF5F9F5),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() {
            futureNotifications = _loadNotifications();
          });
          await Future.wait([_loadVenues(), _loadCurrentLocation()]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: PointsCategoryCard(
                  points: userPoints,
                  pointsError: null,
                  selectedCategory: selectedCategory,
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
              ),
              const SizedBox(height: 8),
              if (isLoadingVenues)
                const HomeVenuesSkeleton()
              else if (venuesError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 24,
                  ),
                  child: Column(
                    children: [
                      Text(venuesError!, textAlign: TextAlign.center),
                      TextButton.icon(
                        onPressed: _loadVenues,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Coba Lagi'),
                      ),
                    ],
                  ),
                )
              else ...[
                _buildVenueCarousel(),
                const SizedBox(height: 20),
                if (_promos.isNotEmpty) ...[
                  _buildPromoSection(),
                  const SizedBox(height: 20),
                ],
                if (searchQuery.trim().isEmpty &&
                    recommendedVenues.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Rekomendasi Venue',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: Color(0xFF1E2A2B),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Dipilih berdasarkan rating, popularitas, jarak, dan olahraga pilihanmu.',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 280,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: recommendedVenues.length,
                      separatorBuilder: (_, index) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final field = recommendedVenues[index];
                        return SizedBox(
                          width: 180,
                          child: VenueCard(
                            field: field,
                            distanceMeters: _distanceTo(field),
                            reason: _recommendationReason(field),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    DetailScreen(field: field),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                if (dataFields.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: Text('Venue tidak ditemukan.')),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _sortLabel(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: Color(0xFF1E2A2B),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _sortSubtitle(),
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _openNearbyVenues,
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF00A32A),
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          icon: const Icon(Icons.near_me_outlined, size: 16),
                          label: const Text('Lihat semua'),
                        ),
                      ],
                    ),
                  ),
                  _buildVenueList(context, dataFields),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPromoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Promo Menarik di Sekitarmu', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF1E2A2B))),
                    SizedBox(height: 3),
                    Text('Diskon dan bonus jam dari venue pilihan.', style: TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PromoListScreen())),
                child: const Text('Lihat semua', style: TextStyle(color: Color(0xFF00A32A), fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 190,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _promos.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final promo = _promos[index];
              return InkWell(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PromoDetailScreen(promoId: promo.id, initialPromo: promo))),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 260,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4))],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 96,
                        width: double.infinity,
                        child: promo.bannerUrl != null
                            ? AppNetworkImage(promo.bannerUrl, fit: BoxFit.cover, fallbackIcon: Icons.local_offer_outlined)
                            : Container(color: const Color(0xFFEAF7EE), alignment: Alignment.center, child: const Icon(Icons.local_offer_rounded, color: Color(0xFF00A32A), size: 34)),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: const Color(0xFFEAF7EE), borderRadius: BorderRadius.circular(999)), child: Text(promo.valueLabel ?? promo.typeLabel ?? 'Promo', style: const TextStyle(color: Color(0xFF008F25), fontSize: 10, fontWeight: FontWeight.w700))),
                            const Spacer(),
                            if (promo.remainingQuota != null)
                              Text('Sisa ${promo.remainingQuota}', style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                          ]),
                          const SizedBox(height: 6),
                          Text(promo.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF1E2A2B))),
                          const SizedBox(height: 2),
                          Text('${promo.scopeLabel} - ${promo.periodLabel ?? '-'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.25)),
                        ]),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildVenueList(BuildContext context, List<FieldModel> fields) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: fields.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 0.72,
        ),
        itemBuilder: (context, index) {
          final field = fields[index];
          return VenueCard(
            field: field,
            distanceMeters: _distanceTo(field),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => DetailScreen(field: field),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.only(top: 52, left: 20, right: 20, bottom: 26),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D9F4B), Color(0xFF00A32A)],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(30),
          bottomRight: Radius.circular(30),
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: InkWell(
                  onTap: isLoadingLocation
                      ? null
                      : () => _loadCurrentLocation(userInitiated: true),
                  borderRadius: BorderRadius.circular(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Lokasi Kamu',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (isLoadingLocation)
                            const Padding(
                              padding: EdgeInsets.only(right: 6),
                              child: SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          const Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: FaIcon(
                              FontAwesomeIcons.locationDot,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              userPosition == null
                                  ? (isLoadingLocation
                                        ? 'Mendeteksi lokasi...'
                                        : 'Lokasi tidak tersedia')
                                  : (userLocationName ??
                                        'Koordinat ${userPosition!.latitude.toStringAsFixed(4)}, ${userPosition!.longitude.toStringAsFixed(4)}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (locationError case final error?)
                        Text(
                          error,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  FutureBuilder<List<NotificationModel>>(
                    future: futureNotifications,
                    builder: (context, snapshot) {
                      final count =
                          snapshot.data?.where((n) => !n.isRead).length ?? 0;

                      return Stack(
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.notifications_outlined,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const NotificationScreen(),
                                ),
                              ).then((_) {
                                if (mounted) {
                                  setState(() {
                                    futureNotifications = _loadNotifications();
                                  });
                                }
                              });
                            },
                          ),
                          if (count > 0)
                            Positioned(
                              right: 8,
                              top: 8,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFF5C5C),
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  '$count',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  GestureDetector(
                    onTap: widget.onProfileTap,
                    child: UserAvatar(
                      url: _userPhotoUrl,
                      radius: 19,
                      initials: _userName.trim().isNotEmpty
                          ? _userName.trim()[0].toUpperCase()
                          : 'U',
                      backgroundColor: Colors.white24,
                      foregroundColor: Colors.white,
                      borderColor: Colors.white30,
                      borderWidth: 1,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _userName.isNotEmpty
                            ? 'Hai, $_userName! Siap main hari ini?'
                            : 'Hai, siap main hari ini?',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Cari lapangan favoritmu dan booking sekarang',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.sports_soccer, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) {
                    setState(() {
                      searchQuery = value;
                    });
                    _persistFilters();
                    _searchDebounce?.cancel();
                    _searchDebounce = Timer(
                      const Duration(milliseconds: 450),
                      () {
                        if (mounted) _loadVenues();
                      },
                    );
                  },
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) {
                    _searchDebounce?.cancel();
                    _loadVenues();
                  },
                  decoration: InputDecoration(
                    hintText: 'Cari venue...',
                    hintStyle: const TextStyle(color: Colors.grey),
                    prefixIcon: const Icon(Icons.search, color: Colors.grey),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              PopupMenuButton<String>(
                tooltip: 'Urutkan',
                initialValue: _sortBy,
                onSelected: (value) {
                  if (value == '__reset__') {
                    _resetSortToDefault();
                    return;
                  }
                  _handleSortSelected(value);
                },
                itemBuilder: (context) => [
                  for (final option in const [
                    ('default', 'Default (Daftar Venue)'),
                    ('nearest', 'Terdekat'),
                    ('cheapest', 'Termurah'),
                    ('expensive', 'Termahal'),
                    ('name', 'Nama A-Z'),
                  ])
                    PopupMenuItem<String>(
                      value: option.$1,
                      child: Row(
                        children: [
                          Icon(
                            _sortBy == option.$1
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            size: 18,
                            color: _sortBy == option.$1
                                ? const Color(0xFF00A32A)
                                : Colors.grey,
                          ),
                          const SizedBox(width: 10),
                          Text(option.$2),
                        ],
                      ),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    value: '__reset__',
                    enabled: _sortBy != _defaultSort,
                    child: Row(
                      children: [
                        Icon(
                          Icons.restart_alt,
                          size: 18,
                          color: _sortBy == _defaultSort
                              ? Colors.grey
                              : const Color(0xFF1E2A2B),
                        ),
                        const SizedBox(width: 10),
                        const Text('Reset urutan'),
                      ],
                    ),
                  ),
                ],
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Icons.tune_rounded,
                    color: Color(0xFF00A32A),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
