import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/api_client.dart';
import '../services/api_service.dart';
import '../constants/reward_rules.dart';
import '../services/session_service.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton_loading.dart';

class PaymentScreen extends StatefulWidget {
  final int paymentId;
  final String paymentUrl;
  final String orderId;
  final double totalPrice;
  final String venueName;
  final String date;
  final String time;

  const PaymentScreen({
    super.key,
    required this.paymentId,
    required this.paymentUrl,
    required this.orderId,
    required this.totalPrice,
    required this.venueName,
    required this.date,
    required this.time,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen>
    with WidgetsBindingObserver {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _isFetchingStatus = false;
  bool _paymentCompleted = false;
  bool _waitingConfirmation = false;
  bool _returnedFromExternal = false;
  String _waitingMessage = 'Memeriksa status pembayaran...';
  Timer? _statusPollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _handleNavigationRequest,
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
            _checkPaymentStatus(silent: true);
          },
          onUrlChange: (change) {
            final url = change.url?.toLowerCase() ?? '';
            final looksPaid =
                url.contains('status_code=200') ||
                url.contains('transaction_status=settlement') ||
                url.contains('transaction_status=capture') ||
                url.contains('/finish');
            if (looksPaid) _checkPaymentStatus(silent: true);
          },
        ),
      );

    if (widget.paymentUrl.isNotEmpty) {
      _controller.loadRequest(Uri.parse(widget.paymentUrl));
    }
  }

  @override
  void dispose() {
    _statusPollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Kembali dari aplikasi pembayaran (DANA/GoPay/dll): langsung tampilkan
    // animasi sukses, lalu status tetap disinkronkan ke backend.
    if (_returnedFromExternal) {
      _completeOptimistically();
      return;
    }
    _setWaiting('Memeriksa status pembayaran...');
    _checkPaymentStatus(silent: true);
    _startStatusPolling();
  }

  /// Menutup halaman pembayaran dengan hasil sukses agar pemanggil menampilkan
  /// animasi pembayaran sukses tanpa menunggu status "pending".
  void _completeOptimistically() {
    if (!mounted || _paymentCompleted) return;
    _paymentCompleted = true;
    _returnedFromExternal = false;
    _statusPollTimer?.cancel();
    Navigator.pop(context, true);
  }

  Future<NavigationDecision> _handleNavigationRequest(
    NavigationRequest request,
  ) async {
    final rawUrl = request.url;
    final uri = Uri.tryParse(rawUrl);
    final scheme = (uri?.scheme ?? '').toLowerCase();
    final lower = rawUrl.toLowerCase();

    // Deep link kembali ke aplikasi dari bridge web / e-wallet.
    if (scheme == 'arenasports') {
      _completeOptimistically();
      return NavigationDecision.prevent;
    }

    // Skema non-web (dana://, intent://, gojek://, shopeeid://, tel:, dll)
    // harus dibuka di aplikasi eksternal/browser, bukan di WebView.
    if (scheme.isNotEmpty &&
        scheme != 'http' &&
        scheme != 'https' &&
        scheme != 'about' &&
        scheme != 'blob' &&
        scheme != 'data') {
      _setWaiting('Menunggu konfirmasi dari aplikasi pembayaran...');
      final launched = await _launchExternal(rawUrl);
      _returnedFromExternal = launched;
      _startStatusPolling();
      return NavigationDecision.prevent;
    }

    final looksFinish = lower.contains('/finish');
    final looksPaid =
        lower.contains('status_code=200') ||
        lower.contains('transaction_status=settlement') ||
        lower.contains('transaction_status=capture') ||
        looksFinish;
    if (looksPaid) {
      if (looksFinish) {
        _completeOptimistically();
        return NavigationDecision.prevent;
      }
      _checkPaymentStatus(silent: true);
      _startStatusPolling();
    }

    // Hindari menampilkan halaman bridge "sedang diproses" Midtrans di WebView.
    if (looksFinish) {
      return NavigationDecision.prevent;
    }

    return NavigationDecision.navigate;
  }

  void _setWaiting(String message) {
    if (!mounted || _paymentCompleted) return;
    setState(() {
      _waitingConfirmation = true;
      _waitingMessage = message;
    });
  }

  Future<bool> _launchExternal(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;

    try {
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}

    // Fallback untuk intent://...#Intent;...;S.browser_fallback_url=...;end
    if (uri.scheme.toLowerCase() == 'intent') {
      final fallback = _extractIntentFallbackUrl(rawUrl);
      if (fallback != null) {
        final fallbackUri = Uri.tryParse(fallback);
        if (fallbackUri != null) {
          try {
            return await launchUrl(
              fallbackUri,
              mode: LaunchMode.externalApplication,
            );
          } catch (_) {}
        }
      }
    }
    return false;
  }

  String? _extractIntentFallbackUrl(String intentUrl) {
    final match = RegExp(
      r'S\.browser_fallback_url=([^;]+)',
    ).firstMatch(intentUrl);
    final encoded = match?.group(1);
    if (encoded == null || encoded.isEmpty) return null;
    return Uri.decodeComponent(encoded);
  }

  void _startStatusPolling() {
    _statusPollTimer?.cancel();
    var attempts = 0;
    _statusPollTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      attempts++;
      if (!mounted || _paymentCompleted || attempts > 40) {
        timer.cancel();
        if (identical(_statusPollTimer, timer)) _statusPollTimer = null;
        return;
      }
      _checkPaymentStatus(silent: true);
    });
  }

  Future<void> _checkPaymentStatus({bool silent = false}) async {
    if (_paymentCompleted || _isFetchingStatus) return;
    _isFetchingStatus = true;

    try {
      final status = await ApiService.instance.paymentStatus(widget.paymentId);
      if (!mounted || _paymentCompleted) return;

      // Backend lama menghitung `is_paid` dari status booking induk, sehingga
      // pembayaran perpanjangan dianggap lunas begitu booking awal sudah lunas.
      // Untuk pembayaran perpanjangan, pakai status payment itu sendiri.
      final isExtensionPayment = status.payment?.bookingExtensionId != null;
      final isPaid = isExtensionPayment
          ? (status.payment?.isPaid ?? false)
          : status.isPaid;

      if (isPaid) {
        _paymentCompleted = true;
        _statusPollTimer?.cancel();
        if (mounted) Navigator.pop(context, true);
        return;
      }

      final statusText = status.payment?.status ?? 'Menunggu';
      final isExpired = const {
        'expired',
        'kadaluarsa',
        'expire',
      }.contains(statusText.toLowerCase());
      if (isExpired) {
        _statusPollTimer?.cancel();
        if (mounted) {
          setState(() {
            _waitingConfirmation = true;
            _waitingMessage =
                'Pembayaran kedaluwarsa. Silakan buat pembayaran baru.';
          });
          if (!silent) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Pembayaran kedaluwarsa. Silakan buat pembayaran baru.',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
        return;
      }

      if (mounted && _waitingConfirmation) {
        setState(() {
          _waitingMessage =
              'Pembayaran belum terkonfirmasi ($statusText). '
              'Jika sudah bayar, tunggu sebentar lalu cek lagi.';
        });
      }

      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Pembayaran belum selesai ($statusText). '
              'Selesaikan pembayaran lalu tunggu sebentar.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on ApiException catch (error) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memeriksa pembayaran: ${error.message}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (error) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memeriksa pembayaran: $error'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      _isFetchingStatus = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: ArenaAppBar(
        title: 'Pembayaran Midtrans',
        centerTitle: false,
      ),
      body: SafeArea(
        child: Stack(
          children: [
            WebViewWidget(controller: _controller),
            if (_isLoading)
              Positioned.fill(
                child: ColoredBox(
                  color: context.appColors.background,
                  child: SkeletonListPage(
                    itemCount: 4,
                    itemHeight: 90,
                    hasHeader: true,
                  ),
                ),
              ),
            if (_waitingConfirmation)
              Positioned.fill(
                child: Container(
                  color: context.appColors.background,
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 72,
                            height: 72,
                            child: CircularProgressIndicator(
                              color: AppColors.primary,
                              strokeWidth: 5,
                            ),
                          ),
                          SizedBox(height: 24),
                          Text(
                            'Memeriksa Pembayaran',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF163B29),
                            ),
                          ),
                          SizedBox(height: 10),
                          Text(
                            _waitingMessage,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: context.appColors.textSecondary,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _isFetchingStatus
                                  ? null
                                  : () => _checkPaymentStatus(silent: false),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Cek Status Pembayaran'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Kembali'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PaymentSuccessScreen extends StatefulWidget {
  const PaymentSuccessScreen({
    super.key,
    required this.venueName,
    required this.date,
    required this.time,
    required this.totalPrice,
    this.isPendingConfirmation = false,
    this.title,
    this.message,
    this.primaryButtonLabel,
    this.onPrimaryPressed,
  });

  final String venueName;
  final String date;
  final String time;
  final double totalPrice;
  final bool isPendingConfirmation;
  final String? title;
  final String? message;
  final String? primaryButtonLabel;
  final VoidCallback? onPrimaryPressed;

  @override
  State<PaymentSuccessScreen> createState() => _PaymentSuccessScreenState();
}

class _PaymentSuccessScreenState extends State<PaymentSuccessScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _contentFade;
  late final Animation<Offset> _contentSlide;

  @override
  void initState() {
    super.initState();
    // Sinkronkan poin hanya untuk pembayaran yang benar-benar berhasil/lunas.
    if (!widget.isPendingConfirmation) {
      unawaited(_syncPointsAfterBooking());
    }
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    )..forward();
    _contentFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.42, 1, curve: Curves.easeOut),
    );
    _contentSlide =
        Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _controller,
            curve: const Interval(0.42, 1, curve: Curves.easeOutCubic),
          ),
        );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _syncPointsAfterBooking() async {
    try {
      await ApiService.instance.profile();
    } catch (_) {
      if (mounted) SessionService.dataRevision.value++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    ).format(widget.totalPrice);

    return Scaffold(
      backgroundColor: context.appColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 30, 28, 24),
          child: Column(
            children: [
              const Spacer(flex: 2),
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final progress = Curves.easeOutBack.transform(
                    _controller.value.clamp(0, 1),
                  );
                  return Transform.scale(scale: progress, child: child);
                },
                child: Container(
                  width: 156,
                  height: 156,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.2),
                        blurRadius: 28,
                        spreadRadius: 8,
                      ),
                    ],
                  ),
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, _) => CustomPaint(
                      painter: _SuccessCheckPainter(
                        progress: Curves.easeInOutCubic.transform(
                          ((_controller.value - 0.2) / 0.55).clamp(0, 1),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: 38),
              SlideTransition(
                position: _contentSlide,
                child: FadeTransition(
                  opacity: _contentFade,
                  child: Column(
                    children: [
                      Text(
                        widget.title ??
                            (widget.isPendingConfirmation
                                ? 'Pengajuan Perpanjangan Terkirim'
                                : 'Pembayaran Berhasil!'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF163B29),
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 10),
                      Text(
                        widget.message ??
                            (widget.isPendingConfirmation
                                ? 'Perpanjangan kamu sudah diajukan. Silakan bayar di venue dan tunggu konfirmasi admin venue.'
                                : 'Pembayaran sudah terverifikasi dan booking kamu selesai.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.appColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      SizedBox(height: 28),
                      Text(
                        widget.venueName,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '${widget.date}\n${widget.time}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.appColors.textSecondary),
                      ),
                      SizedBox(height: 18),
                      Text(
                        amount,
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (!widget.isPendingConfirmation) ...[
                        SizedBox(height: 18),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: context.appColors.lightGreen,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFBFE5CB)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.stars_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '+${RewardRules.kBookingRewardPoints} Poin ditambahkan ke akun Anda',
                                  style: const TextStyle(
                                    color: Color(0xFF166534),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: context.isDark
                                ? const Color(0xFF2B2110)
                                : const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: context.isDark
                                  ? const Color(0xFF5C4218)
                                  : const Color(0xFFFED7AA),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: context.isDark
                                    ? const Color(0xFFFBBF24)
                                    : const Color(0xFFC2410C),
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Status: Menunggu pembayaran di venue & konfirmasi admin venue',
                                  style: TextStyle(
                                    color: context.isDark
                                        ? const Color(0xFFFDE68A)
                                        : const Color(0xFF9A3412),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Spacer(flex: 3),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: widget.onPrimaryPressed ??
                      () {
                        if (widget.isPendingConfirmation) {
                          Navigator.pop(context);
                          return;
                        }
                        Navigator.pushNamedAndRemoveUntil(
                          context,
                          '/home',
                          (route) => false,
                        );
                      },
                  icon: Icon(widget.isPendingConfirmation
                      ? Icons.receipt_long_outlined
                      : Icons.home_outlined),
                  label: Text(widget.primaryButtonLabel ??
                      (widget.isPendingConfirmation
                          ? 'Kembali ke Riwayat Booking'
                          : 'Kembali ke Beranda')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuccessCheckPainter extends CustomPainter {
  const _SuccessCheckPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final checkPath = Path()
      ..moveTo(size.width * 0.25, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.7)
      ..lineTo(size.width * 0.76, size.height * 0.34);
    final metrics = checkPath.computeMetrics().toList();
    if (metrics.isEmpty) return;

    final animatedPath = metrics.first.extractPath(
      0,
      metrics.first.length * progress,
    );
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(animatedPath, paint);
  }

  @override
  bool shouldRepaint(covariant _SuccessCheckPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

