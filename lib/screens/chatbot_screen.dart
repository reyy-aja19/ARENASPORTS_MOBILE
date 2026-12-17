import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';

import '../models/field_model.dart';
import '../models/promo_model.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../theme/app_theme.dart';
import '../utils/currency_format.dart';
import '../widgets/app_network_image.dart';
import '../widgets/app_ui.dart';
import '../widgets/areno_logo.dart';
import '../widgets/points_category_card.dart';
import 'detail_screen.dart';
import 'promo_detail_screen.dart';

class ChatbotScreen extends StatefulWidget {
  const ChatbotScreen({super.key});

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> {
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];

  bool _isTyping = false;
  bool _isLocating = false;
  bool _isOffline = false;
  double? _latitude;
  double? _longitude;
  String? _firstName;

  static const List<({String label, IconData icon, String prompt})>
  _quickActions = [
    (
      label: 'Cari Lapangan',
      icon: Icons.search_rounded,
      prompt: 'Rekomendasi lapangan terdekat',
    ),
    (
      label: 'Cek Harga',
      icon: Icons.sell_outlined,
      prompt: 'Harga sewa lapangan',
    ),
    (
      label: 'Info Promo',
      icon: Icons.local_offer_outlined,
      prompt: 'Info promo terbaru',
    ),
    (
      label: 'Bantuan Booking',
      icon: Icons.event_available_outlined,
      prompt: 'Cara booking lapangan',
    ),
    (
      label: 'Poin & Reward',
      icon: Icons.star_outline_rounded,
      prompt: 'Poin dan reward',
    ),
    (
      label: 'Pertanyaan Lainnya',
      icon: Icons.help_outline_rounded,
      prompt: '__other__',
    ),
  ];

  static const List<({String label, IconData icon, String prompt})>
  _suggestionChips = [
    (
      label: 'Promo terbaru',
      icon: Icons.local_offer_outlined,
      prompt: 'Info promo terbaru',
    ),
    (
      label: 'Booking sekarang',
      icon: Icons.calendar_today_rounded,
      prompt: 'Cara booking lapangan',
    ),
    (
      label: 'Poin saya',
      icon: Icons.stars_rounded,
      prompt: 'Cara mendapatkan dan menukar poin reward',
    ),
    (
      label: 'Open match',
      icon: Icons.groups_rounded,
      prompt: 'Apa itu open match dan cara ikutnya?',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _initGreeting();
    _detectLocation(silent: true);
  }

  Future<void> _initGreeting() async {
    String? firstName;
    try {
      final user = await SessionService.currentUser();
      final rawName = (user?['name'] ?? '').toString().trim();
      if (rawName.isNotEmpty) {
        firstName = rawName.split(RegExp(r'\s+')).first;
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _firstName = firstName;
      if (_messages.isEmpty) {
        _addInitialGreeting();
      }
    });
  }

  void _addInitialGreeting() {
    final namePart = _firstName != null && _firstName!.isNotEmpty
        ? ', $_firstName'
        : '';
    _messages.add(
      ChatMessage(
        text:
            'Halo$namePart! Saya ArenaSports AI. Saya siap membantu kamu mencari lapangan, melakukan booking, dan menjawab pertanyaan seputar ArenaSports.',
        isUser: false,
        time: DateTime.now(),
        showQuickActions: true,
      ),
    );
  }

  @override
  void dispose() {
    _inputController.dispose();
    _inputFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _addBotMessage(
    String text, {
    List<Map<String, dynamic>> courts = const [],
    List<Map<String, dynamic>> promos = const [],
    bool isError = false,
    bool isOffline = false,
    String? retryText,
  }) {
    _messages.add(
      ChatMessage(
        text: text,
        isUser: false,
        time: DateTime.now(),
        courts: courts,
        promos: promos,
        isError: isError,
        isOffline: isOffline,
        retryText: retryText,
      ),
    );
  }

  void _addUserMessage(String text) {
    _messages.add(ChatMessage(text: text, isUser: true, time: DateTime.now()));
  }

  Future<void> _scrollToBottom() async {
    await Future.delayed(const Duration(milliseconds: 90));
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _detectLocation({bool silent = false}) async {
    if (_isLocating) return;
    setState(() => _isLocating = true);

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (!silent && mounted) {
          _showSnackBar(
            'Aktifkan layanan lokasi untuk mencari venue terdekat.',
            AppColors.warning,
          );
        }
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && !silent) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!silent && mounted) {
          _showSnackBar('Izin lokasi tidak diberikan.', AppColors.warning);
        }
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return;
      setState(() {
        _latitude = position.latitude;
        _longitude = position.longitude;
      });
      if (!silent) {
        _showSnackBar(
          'Lokasi aktif. Rekomendasi venue terdekat diperbarui.',
          AppColors.primary,
        );
      }
    } on TimeoutException {
      if (!silent && mounted) {
        _showSnackBar('Waktu mendapatkan lokasi habis.', AppColors.warning);
      }
    } catch (_) {
      if (!silent && mounted) {
        _showSnackBar(
          'Lokasi tidak dapat diambil. Coba lagi.',
          AppColors.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  bool _looksLikeOfflineError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network') ||
        msg.contains('connection') ||
        msg.contains('koneksi') ||
        msg.contains('internet') ||
        msg.contains('timeout');
  }

  Future<void> _sendMessage(
    String text, {
    bool skipDuplicateUser = false,
  }) async {
    final message = text.trim();
    if (message.isEmpty || _isTyping) return;

    if (!skipDuplicateUser) {
      _addUserMessage(message);
    }
    _inputController.clear();
    setState(() {
      _isTyping = true;
      _isOffline = false;
    });
    await _scrollToBottom();

    try {
      final data = await ApiService.instance.chatbot(
        message,
        latitude: _latitude,
        longitude: _longitude,
      );

      final reply =
          (data['reply'] ??
                  data['answer'] ??
                  data['message'] ??
                  data['response'])
              ?.toString()
              .trim();
      final cardsRaw = data['courts'] ?? data['cards'] ?? data['venues'] ?? data['data'];
      final cards = (cardsRaw is List ? cardsRaw : const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final promosRaw = data['promos'] ?? data['promo_list'] ?? data['promo'];
      final promos = (promosRaw is List ? promosRaw : const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

      // Hanya tampilkan kartu yang memang dikirim API untuk intent yang relevan.
      // Jangan pakai fallback lokal yang memunculkan lapangan/promo di setiap chat.

      if (!mounted) return;
      final resolvedReply = (reply == null || reply.isEmpty)
          ? (promos.isNotEmpty
                ? 'Ini promo yang sedang tersedia untuk kamu:'
                : cards.isNotEmpty
                    ? 'Berikut rekomendasi yang bisa kamu cek:'
                    : 'Maaf, saya belum memahami pertanyaan itu. Coba tanyakan dengan kata kunci lain ya.')
          : reply;
      setState(() {
        _addBotMessage(resolvedReply, courts: cards, promos: promos);
        _isTyping = false;
        _isOffline = false;
      });
    } catch (e) {
      if (!mounted) return;
      final offline = _looksLikeOfflineError(e);
      final errorText = e is ApiException
          ? e.message
          : (offline
                ? 'Tidak ada koneksi internet. Periksa jaringan kamu lalu coba lagi.'
                : 'Maaf, asisten sedang mengalami kendala. Coba lagi beberapa saat.');
      setState(() {
        _isOffline = offline;
        _addBotMessage(
          errorText,
          isError: true,
          isOffline: offline,
          retryText: message,
        );
        _isTyping = false;
      });
    }
    await _scrollToBottom();
  }

  void _handleQuickAction(String prompt) {
    if (prompt == '__other__') {
      _openMoreTopicsSheet();
      return;
    }
    _sendMessage(prompt);
  }

  void _openMoreTopicsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.appColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        const topics = [
          (
            'Metode Pembayaran',
            'Apa saja metode pembayaran yang tersedia?',
            Icons.payments_outlined,
          ),
          (
            'Gabung Open Match',
            'Bagaimana cara gabung atau buat Open Match?',
            Icons.groups_outlined,
          ),
          (
            'Daftarkan Venue',
            'Bagaimana cara mendaftarkan venue olahraga saya?',
            Icons.storefront_outlined,
          ),
          (
            'Perpanjang Jam Main',
            'Bagaimana cara perpanjang durasi booking?',
            Icons.more_time_rounded,
          ),
        ];

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.appColors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                SizedBox(height: 16),
                Text(
                  'Topik Bantuan Lainnya',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.appColors.textPrimary,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Pilih pertanyaan cepat atau tulis pertanyaanmu sendiri.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.appColors.textSecondary,
                  ),
                ),
                SizedBox(height: 14),
                ...topics.map((item) {
                  return Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        _sendMessage(item.$2);
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: context.appColors.background,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: context.appColors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: context.appColors.lightGreen,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                item.$3,
                                size: 18,
                                color: AppColors.primary,
                              ),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.$1,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: context.appColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    item.$2,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: context.appColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 14,
                              color: context.appColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 4),
                AppSecondaryButton(
                  label: 'Tulis Pertanyaan Sendiri',
                  icon: Icons.edit_outlined,
                  softFill: true,
                  height: 44,
                  onPressed: () {
                    Navigator.pop(sheetCtx);
                    _inputFocus.requestFocus();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _resetConversation() {
    setState(() {
      _messages.clear();
      _isOffline = false;
      _addInitialGreeting();
    });
  }

  void _clearConversationToEmpty() {
    setState(() {
      _messages.clear();
      _isOffline = false;
    });
  }

  int? _extractVenueId(Map<String, dynamic> court) {
    int? asInt(dynamic value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '');
    }

    final type = (court['type'] ?? '').toString().toLowerCase();
    final venueId = asInt(court['venue_id']) ?? asInt(court['venueId']);
    if (venueId != null && venueId > 0) return venueId;

    final id = asInt(court['id']);
    if (id != null && id > 0 && type != 'promo') {
      // Untuk kartu venue/court, id bisa berupa venue id.
      return id;
    }

    final url = (court['url'] ?? court['link'] ?? '').toString();
    for (final pattern in [
      RegExp(r'/user/venue/(\d+)'),
      RegExp(r'/venue/(\d+)'),
      RegExp(r'[?&]venue_id=(\d+)'),
    ]) {
      final match = pattern.firstMatch(url);
      final parsed = int.tryParse(match?.group(1) ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  void _openVenue(Map<String, dynamic> court) {
    final venueId = _extractVenueId(court);
    if (venueId == null || venueId <= 0) {
      _showSnackBar(
        'Detail venue belum tersedia untuk rekomendasi ini.',
        AppColors.error,
      );
      return;
    }

    final venueName = (court['venue_name'] ?? court['title'] ?? court['name'])
            ?.toString()
            .trim();
    final type = (court['type_label'] ?? court['court_type'] ?? court['type'])
            ?.toString()
            .trim();
    final image = (court['image_url'] ?? court['image'] ?? court['banner_url'])
        ?.toString();
    final address = (court['venue_address'] ?? court['address'] ?? court['meta'])
        ?.toString();

    final field = FieldModel(
      id: venueId,
      name: (venueName != null && venueName.isNotEmpty)
          ? venueName
          : 'Venue ArenaSports',
      type: (type != null && type.isNotEmpty) ? type : 'Umum',
      price: (court['price'] as num?)?.toInt() ?? 0,
      imageUrl: image,
      address: address,
      rating: (court['rating'] as num?)?.toDouble() ?? 0,
      reviewCount: (court['review_count'] as num?)?.toInt() ?? 0,
      distanceKm: (court['distance_km'] as num?)?.toDouble(),
    );

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DetailScreen(field: field)),
    );
  }

  String _formatTime(DateTime time) {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    return '$hh.$mm';
  }

  String _cleanBotText(String text) {
    var cleaned = text.replaceAll('\r\n', '\n');
    // Bold/italic markers
    cleaned = cleaned.replaceAll('***', '');
    cleaned = cleaned.replaceAll('**', '');
    cleaned = cleaned.replaceAll('__', '');
    // Inline single * or _ used as emphasis (keep bullet markers below)
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'(?<!\*)\*(?!\s)([^*\n]+?)(?<!\s)\*(?!\*)'),
      (m) => m.group(1) ?? '',
    );
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'_(?!\s)([^_\n]+?)(?<!\s)_'),
      (m) => m.group(1) ?? '',
    );
    // Headings
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'^\s{0,3}#{1,6}\s+', multiLine: true),
      (_) => '',
    );
    // Bullets: "* " or "- " at line start -> "- "
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'^\s*[\*\-]\s+', multiLine: true),
      (_) => '- ',
    );
    // Cleanup leftover stray asterisks
    cleaned = cleaned.replaceAll('*', '');
    // Collapse 3+ newlines
    cleaned = cleaned.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return cleaned.trim();
  }

  void _showSnackBar(String message, [Color color = AppColors.error]) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      resizeToAvoidBottomInset: true,
      body: Column(
        children: [
          _buildHeader(),
          if (_isOffline) _buildOfflineBanner(),
          Expanded(
            child: _messages.isEmpty
                ? _buildEmptyState()
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    itemCount: _messages.length + (_isTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (_isTyping && index == _messages.length) {
                        return _buildTypingBubble();
                      }
                      final msg = _messages[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildMessageBubble(msg),
                          if (msg.showQuickActions) ...[
                            const SizedBox(height: 12),
                            _buildQuickActionsCard(),
                          ],
                        ],
                      );
                    },
                  ),
          ),
          _buildQuickSuggestionsBar(),
          _buildInputArea(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.darkGreen],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: 'Kembali',
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: context.appColors.surface,
                  size: 20,
                ),
              ),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: context.appColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                    ),
                    child: const ArenoLogo(size: 36, animate: true),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: _isOffline
                            ? AppColors.warning
                            : const Color(0xFF34D399),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.primary, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'ArenaSports AI',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.appColors.surface,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: _isOffline
                                      ? AppColors.warning
                                      : const Color(0xFF34D399),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _isOffline ? 'Offline' : 'Online',
                                style: TextStyle(
                                  color: context.appColors.surface,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Asisten Booking Lapangan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: _latitude == null
                    ? 'Aktifkan lokasi'
                    : 'Perbarui lokasi',
                onPressed: _isLocating ? null : () => _detectLocation(),
                icon: _isLocating
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.appColors.surface,
                        ),
                      )
                    : Icon(
                        _latitude == null
                            ? Icons.location_off_outlined
                            : Icons.location_on_rounded,
                        color: context.appColors.surface,
                        size: 21,
                      ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Menu lainnya',
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: context.appColors.surface,
                ),
                onSelected: (value) {
                  if (value == 'reset') {
                    _resetConversation();
                  } else if (value == 'clear') {
                    _clearConversationToEmpty();
                  } else if (value == 'location') {
                    _detectLocation();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'reset',
                    child: Row(
                      children: [
                        Icon(Icons.refresh_rounded, size: 18),
                        SizedBox(width: 10),
                        Text('Mulai Percakapan Baru'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'location',
                    child: Row(
                      children: [
                        Icon(Icons.my_location_rounded, size: 18),
                        SizedBox(width: 10),
                        Text('Perbarui Lokasi GPS'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'clear',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline_rounded, size: 18),
                        SizedBox(width: 10),
                        Text('Bersihkan Layar Chat'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOfflineBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: AppColors.warning.withValues(alpha: 0.18),
      child: Row(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            size: 16,
            color: Color(0xFF925E00),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Koneksi internet terputus. Periksa jaringan kamu.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF784E00),
              ),
            ),
          ),
          TextButton(
            onPressed: _resetConversation,
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF784E00),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Reset',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(20),
      child: Column(
        children: [
          SizedBox(height: 16),
          Container(
            width: 72,
            height: 72,
            padding: EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.appColors.lightGreen,
              shape: BoxShape.circle,
            ),
            child: ArenoLogo(size: 50, animate: true),
          ),
          SizedBox(height: 14),
          Text(
            'Mulai Chat dengan ArenaSports AI',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: context.appColors.textPrimary,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Tanyakan jadwal, harga lapangan, promo aktif, atau minta rekomendasi venue terdekat.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: context.appColors.textSecondary,
              height: 1.45,
            ),
          ),
          SizedBox(height: 20),
          _buildQuickActionsCard(),
        ],
      ),
    );
  }

  Widget _buildQuickActionsCard() {
    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appColors.lightGreen.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: AppColors.primary,
              ),
              SizedBox(width: 6),
              Text(
                'Apa yang ingin kamu lakukan?',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: context.appColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: NeverScrollableScrollPhysics(),
            itemCount: _quickActions.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              mainAxisExtent: 64,
            ),
            itemBuilder: (context, index) {
              final action = _quickActions[index];
              return Material(
                color: context.appColors.surface,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: () => _handleQuickAction(action.prompt),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.appColors.border),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(action.icon, size: 19, color: AppColors.primary),
                        SizedBox(height: 4),
                        Text(
                          action.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: context.appColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage msg) {
    final timeStr = _formatTime(msg.time);

    if (msg.isUser) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 8),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.76,
            ),
            decoration: const BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(4),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  msg.text,
                  style: TextStyle(
                    color: context.appColors.surface,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      timeStr,
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(
                      Icons.done_all_rounded,
                      size: 13,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final bubbleColor = msg.isError
        ? (msg.isOffline ? Color(0xFFFFF8E8) : Color(0xFFFEF2F2))
        : context.appColors.surface;
    final bubbleBorder = msg.isError
        ? (msg.isOffline
              ? AppColors.warning.withValues(alpha: 0.5)
              : AppColors.error.withValues(alpha: 0.4))
        : context.appColors.border;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                padding: EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: context.appColors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: const ArenoLogo(size: 24, animate: false),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 9),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.78,
                  ),
                  decoration: BoxDecoration(
                    color: bubbleColor,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(4),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                    ),
                    border: Border.all(color: bubbleBorder),
                    boxShadow: AppShadows.subtle,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (msg.isError)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                msg.isOffline
                                    ? Icons.wifi_off_rounded
                                    : Icons.error_outline_rounded,
                                size: 15,
                                color: msg.isOffline
                                    ? Color(0xFFB26A00)
                                    : AppColors.error,
                              ),
                              SizedBox(width: 5),
                              Text(
                                msg.isOffline
                                    ? 'Koneksi Terputus'
                                    : 'Gagal Memuat Jawaban',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: msg.isOffline
                                      ? Color(0xFFB26A00)
                                      : AppColors.error,
                                ),
                              ),
                            ],
                          ),
                        ),
                      Text(
                        _cleanBotText(msg.text),
                        style: TextStyle(
                          color: context.appColors.textPrimary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            timeStr,
                            style: TextStyle(
                              fontSize: 10,
                              color: context.appColors.textSecondary,
                            ),
                          ),
                          if (msg.isError && msg.retryText != null) ...[
                            const SizedBox(width: 12),
                            InkWell(
                              onTap: () => _sendMessage(
                                msg.retryText!,
                                skipDuplicateUser: true,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.refresh_rounded,
                                      size: 13,
                                      color: AppColors.primary,
                                    ),
                                    SizedBox(width: 3),
                                    Text(
                                      'Coba Lagi',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (msg.courts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 40),
              child: SizedBox(
                height: 128,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: msg.courts.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) =>
                      _buildCourtCard(msg.courts[index]),
                ),
              ),
            ),
          ],
          if (msg.promos.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 40),
              child: SizedBox(
                height: 150,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: msg.promos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) =>
                      _buildPromoCard(msg.promos[index]),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCourtCard(Map<String, dynamic> court) {
    final rawName = (court['name'] ?? court['title'])?.toString().trim() ?? '';
    final venueName = (court['venue_name'] ?? court['meta'])?.toString().trim();
    final type = (court['type_label'] ?? court['court_type'] ?? court['type'])
            ?.toString()
            .trim();
    final price = (court['price'] as num?)?.toInt() ?? 0;
    final distance = (court['distance_km'] as num?)?.toDouble();
    final rating = (court['rating'] as num?)?.toDouble() ?? 0;
    final address = (court['venue_address'] ?? court['address'] ?? court['subtitle'])
        ?.toString()
        .trim();
    final image = (court['image_url'] ?? court['image'] ?? court['banner_url'])
        ?.toString();

    final safeName = rawName.isNotEmpty ? rawName : 'Lapangan';
    final displayTitle = (venueName != null &&
            venueName.isNotEmpty &&
            venueName.toLowerCase() != safeName.toLowerCase())
        ? '$venueName - $safeName'
        : safeName;
    final typeLabel = (type != null && type.isNotEmpty) ? type : 'Venue';

    return Material(
      color: context.appColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => _openVenue(court),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 266,
          padding: EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.appColors.border),
            boxShadow: AppShadows.subtle,
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AppNetworkImage(
                  image ?? '',
                  width: 86,
                  height: 106,
                  fit: BoxFit.cover,
                  errorWidget: _courtPlaceholder(typeLabel),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: context.appColors.lightGreen,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                typeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                            if (rating > 0) ...[
                              SizedBox(width: 6),
                              Icon(
                                Icons.star_rounded,
                                size: 12,
                                color: AppColors.warning,
                              ),
                              SizedBox(width: 2),
                              Text(
                                rating.toStringAsFixed(1),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.appColors.textPrimary,
                                ),
                              ),
                            ],
                          ],
                        ),
                        SizedBox(height: 5),
                        Text(
                          displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: context.appColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          distance != null
                              ? '${distance.toStringAsFixed(1)} km${(address != null && address.isNotEmpty) ? ' - $address' : ''}'
                              : ((address != null && address.isNotEmpty)
                                    ? address
                                    : 'Tersedia di ArenaSports'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: context.appColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            price > 0
                                ? '${formatRupiah(price)}/jam'
                                : 'Cek jadwal',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: context.appColors.lightGreen,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Lihat Detail',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                              SizedBox(width: 3),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 11,
                                color: AppColors.primary,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _courtPlaceholder(String sport) {
    return Container(
      width: 86,
      height: 106,
      color: context.appColors.lightGreen,
      child: Icon(
        PointsCategoryCard.iconForSport(sport),
        color: AppColors.primary,
        size: 30,
      ),
    );
  }

  void _openPromo(Map<String, dynamic> promo) {
    try {
      final model = PromoModel.fromJson(promo);
      if (model.id <= 0) {
        _showSnackBar('Detail promo tidak tersedia.', AppColors.error);
        return;
      }
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              PromoDetailScreen(promoId: model.id, initialPromo: model),
        ),
      );
    } catch (_) {
      _showSnackBar('Detail promo tidak tersedia.', AppColors.error);
    }
  }

  Widget _buildPromoCard(Map<String, dynamic> promo) {
    final model = PromoModel.fromJson(promo);
    final title = model.name;
    final subtitle = (model.venueName != null && model.venueName!.isNotEmpty)
        ? model.venueName!
        : (model.description ?? 'Promo ArenaSports');
    final badge = (model.valueLabel != null && model.valueLabel!.isNotEmpty)
        ? model.valueLabel!
        : (model.typeLabel ?? 'Promo');
    final period = model.periodLabel ?? '';

    return Material(
      color: context.appColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => _openPromo(promo),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 240,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.appColors.border),
            boxShadow: AppShadows.subtle,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                child: AppNetworkImage(
                  model.bannerUrl,
                  width: 240,
                  height: 78,
                  fit: BoxFit.cover,
                  errorWidget: Container(
                    width: 240,
                    height: 78,
                    color: context.appColors.lightGreen,
                    child: Icon(
                      Icons.local_offer_rounded,
                      color: AppColors.primary,
                      size: 28,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: context.appColors.lightGreen,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        Spacer(),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 13,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                    SizedBox(height: 5),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: context.appColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      period.isNotEmpty ? '$subtitle - $period' : subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: context.appColors.textSecondary,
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
  }

  Widget _buildTypingBubble() {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            padding: EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: context.appColors.surface,
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.25),
              ),
            ),
            child: ArenoLogo(size: 24, animate: true),
          ),
          SizedBox(width: 8),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: context.appColors.surface,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
              border: Border.all(color: context.appColors.border),
              boxShadow: AppShadows.subtle,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TypingDots(),
                SizedBox(width: 8),
                Text(
                  'Mengetik...',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.appColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickSuggestionsBar() {
    return Container(
      height: 44,
      color: context.appColors.background,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        itemCount: _suggestionChips.length,
        separatorBuilder: (_, _) => SizedBox(width: 8),
        itemBuilder: (context, index) {
          final chip = _suggestionChips[index];
          return Material(
            color: context.appColors.lightGreen,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              onTap: _isTyping ? null : () => _sendMessage(chip.prompt),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.16),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(chip.icon, size: 14, color: AppColors.primary),
                    SizedBox(width: 6),
                    Text(
                      chip.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.darkGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInputArea() {
    return Container(
      decoration: BoxDecoration(
        color: context.appColors.surface,
        border: Border(top: BorderSide(color: context.appColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: context.appColors.background,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: context.appColors.border),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: 'Topik bantuan',
                        onPressed: _isTyping ? null : _openMoreTopicsSheet,
                        icon: Icon(
                          Icons.add_circle_outline_rounded,
                          color: context.appColors.textSecondary,
                          size: 22,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          focusNode: _inputFocus,
                          minLines: 1,
                          maxLines: 4,
                          onSubmitted: _sendMessage,
                          onTap: _scrollToBottom,
                          textInputAction: TextInputAction.send,
                          style: TextStyle(
                            fontSize: 14,
                            color: context.appColors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Tulis pesan...',
                            hintStyle: TextStyle(
                              color: context.appColors.textSecondary,
                              fontSize: 14,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 4,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: _isTyping
                      ? AppColors.primary.withValues(alpha: 0.45)
                      : AppColors.primary,
                  shape: BoxShape.circle,
                  boxShadow: _isTyping
                      ? null
                      : [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                ),
                child: IconButton(
                  tooltip: 'Kirim pesan',
                  icon: Icon(
                    Icons.send_rounded,
                    color: context.appColors.surface,
                    size: 20,
                  ),
                  onPressed: _isTyping
                      ? null
                      : () => _sendMessage(_inputController.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (index) {
            final phase = (_controller.value - index * 0.2) % 1.0;
            final active = phase >= 0 && phase <= 0.5;
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: active
                    ? AppColors.primary
                    : AppColors.primary.withValues(alpha: 0.28),
                shape: BoxShape.circle,
              ),
            );
          }),
        );
      },
    );
  }
}

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime time;
  final List<Map<String, dynamic>> courts;
  final List<Map<String, dynamic>> promos;
  final bool showQuickActions;
  final bool isError;
  final bool isOffline;
  final String? retryText;

  ChatMessage({
    required this.text,
    required this.isUser,
    required this.time,
    this.courts = const [],
    this.promos = const [],
    this.showQuickActions = false,
    this.isError = false,
    this.isOffline = false,
    this.retryText,
  });
}
