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
import '../widgets/promo_ticket_logo.dart';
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

  const HomeScreen({
    super.key,
    this.onProfileTap,
    this.onRewardsTap,
  });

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
      'Promo Spesial ⚡',
      'Booking Lapangan\nLebih Mudah!',
      'Main lebih seru, harga lebih hemat ✨',
    ),
    (
      'Main Bareng ⚽',
      'Temukan Venue Terbaik\nDi Sekitarmu',
      'Cek jadwal real-time tanpa ribet',
    ),
    (
      'Arena Rewards 🏆',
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

  String _recommendationReason(FieldModel field) {
    final distance = _distanceTo(field);
    final trusted = field.reviewCount >= 3 && field.rating > 0;
    if (distance != null && distance <= 3000) {
      final km = (distance / 1000).toStringAsFixed(1);
      return 'Terdekat • $km km';
    }
    if (trusted && field.rating >= 4.5) {
      return 'Rating tinggi ${field.rating.toStringAsFixed(1)}';
    }
    if (field.reviewCount >= 5) {
      return 'Populer • ${field.reviewCount} ulasan';
    }
    if (selectedCategory != 'Semua') {
      return 'Cocok untuk $selectedCategory';
    }
    if (field.sports.isNotEmpty) {
      return 'Pilihan ${field.sports.first}';
    }
    return 'Pilihan populer';
  }

  void _openNearbyVenues() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NearbyVenuesScreen(
          initialQuery: searchQuery.trim().isEmpty ? null : searchQuery.trim(),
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

  void _handleVoucherCta() {
    if (widget.onRewardsTap != null) {
      widget.onRewardsTap!();
      return;
    }
    _openPromos();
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
        return userPosition == null
            ? 'Venue Terdekat'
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
        return 'Diurutkan berdasarkan nama A-Z';
      case 'nearest':
      default:
        return userPosition == null
            ? 'Aktifkan lokasi untuk urutan terdekat'
            : 'Diurutkan dari lokasimu saat ini';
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
            'Lokasi diperlukan untuk menampilkan venue terdekat. Aktifkan GPS perangkat.',
          ),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Nyalakan',
            onPressed: () => _loadCurrentLocation(userInitiated: true),
          ),
        ),
      );
      _loadCurrentLocation(userInitiated: true);
    }
  }

  Widget _buildPromoCarousel() {
    final useApiPromos = _promos.isNotEmpty;
    final count = _carouselSlideCount;

    return Column(
      children: [
        SizedBox(
          height: 176,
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
                  ? (promo.valueLabel ?? promo.typeLabel ?? 'Promo Spesial ⚡')
                  : fallbackCopy.$1;
              final titleText = promo != null ? promo.name : fallbackCopy.$2;
              final subtitleText = promo != null
                  ? '${promo.scopeLabel} • ${promo.periodLabel ?? 'Berlaku sekarang'}'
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
                            errorBuilder: (_, _, _) => Container(
                              color: AppColors.darkGreen,
                            ),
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
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    titleText,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    subtitleText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.86,
                                      ),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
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
                color: active ? AppColors.primary : const Color(0xFFD0DBD4),
                borderRadius: BorderRadius.circular(999),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildVoucherCard() {
    final highlightPromo = _promos.isNotEmpty ? _promos.first : null;
    final title = highlightPromo != null
        ? highlightPromo.name
        : 'Voucher Spesial';
    final subtitle = highlightPromo != null
        ? '${highlightPromo.valueLabel ?? 'Diskon spesial'} • ${highlightPromo.scopeLabel}'
        : 'Tukar poin atau klaim voucher untuk booking lebih hemat!';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: Material(
        color: AppColors.lightGreen,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: InkWell(
          onTap: highlightPromo != null
              ? () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PromoDetailScreen(
                      promoId: highlightPromo.id,
                      initialPromo: highlightPromo,
                    ),
                  ),
                )
              : _handleVoucherCta,
          borderRadius: BorderRadius.circular(AppRadius.card),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.16),
              ),
            ),
            child: Row(
              children: [
                const PromoTicketLogo(size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.darkGreen,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                InkWell(
                  onTap: _handleVoucherCta,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Ambil',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dataFields = filteredFields;
    final sports = _backendSports;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: ArenaRefreshIndicator(
        onRefresh: () async {
          setState(() {
            futureNotifications = _loadNotifications();
          });
          await Future.wait([_loadVenues(), _loadCurrentLocation()]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 104),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: SectionHeader(
                  title: 'Kategori Olahraga',
                  actionLabel: 'Lihat semua',
                  onAction: _openNearbyVenues,
                ),
              ),
              const SizedBox(height: 12),
              PointsCategoryCard(
                points: userPoints,
                selectedCategory: selectedCategory,
                availableSports: sports,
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
                const SizedBox(height: 16),
                _buildVoucherCard(),
                const SizedBox(height: 22),
                if (searchQuery.trim().isEmpty &&
                    recommendedVenues.isNotEmpty) ...[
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
                    height: 232,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.page,
                      ),
                      itemCount: recommendedVenues.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final field = recommendedVenues[index];
                        return SizedBox(
                          width: 186,
                          child: VenueCard(
                            field: field,
                            compact: true,
                            distanceMeters: _distanceTo(field),
                            reason: _recommendationReason(field),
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
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.25);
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
          mainAxisExtent: 204 * textScale,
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
    final hasCustomSort = _sortBy != _defaultSort;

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
                                    ? 'Hai, $_userName 👋'
                                    : 'Hai, siap main? 👋',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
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
                                snapshot.data
                                    ?.where((n) => !n.isRead)
                                    .length ??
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
                                    icon: const Icon(
                                      Icons.notifications_none_rounded,
                                      color: Colors.white,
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
                                        style: const TextStyle(
                                          color: Colors.white,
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
                        const SizedBox(width: 10),
                        UserAvatar(
                          url: _userPhotoUrl,
                          radius: 21,
                          name: _userName,
                          onTap: widget.onProfileTap,
                          backgroundColor: AppColors.lightGreen,
                          foregroundColor: AppColors.primary,
                          borderColor: Colors.white.withValues(alpha: 0.45),
                          borderWidth: 1.5,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Material(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: _openNearbyVenues,
                              child: Container(
                                height: 48,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.search_rounded,
                                      color: AppColors.textSecondary,
                                      size: 21,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        searchQuery.trim().isEmpty
                                            ? 'Cari venue, lokasi, atau olahraga...'
                                            : searchQuery,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: searchQuery.trim().isEmpty
                                              ? AppColors.textSecondary
                                              : AppColors.textPrimary,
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
                        PopupMenuButton<String>(
                          tooltip: 'Urutkan & Filter',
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
                                          ? Icons.radio_button_checked_rounded
                                          : Icons.radio_button_off_rounded,
                                      size: 18,
                                      color: _sortBy == option.$1
                                          ? AppColors.primary
                                          : AppColors.textSecondary,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(option.$2),
                                  ],
                                ),
                              ),
                            const PopupMenuDivider(),
                            PopupMenuItem<String>(
                              value: '__reset__',
                              enabled: hasCustomSort,
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.restart_alt_rounded,
                                    size: 18,
                                    color: hasCustomSort
                                        ? AppColors.textPrimary
                                        : AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 10),
                                  const Text('Reset urutan'),
                                ],
                              ),
                            ),
                          ],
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
                                child: const Icon(
                                  Icons.tune_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                              if (hasCustomSort)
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
