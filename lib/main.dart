import 'package:material_ui/material_ui.dart';

// Import Screens
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/change_password_screen.dart';
import 'screens/forgot_password_screen.dart';
import 'screens/reset_password_screen.dart';
import 'screens/change_pin_screen.dart';
import 'screens/terms_screen.dart';
import 'screens/privacy_screen.dart';
import 'screens/request_admin_screen.dart';
import 'screens/history_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/match_screen.dart';
import 'screens/point_screen.dart';
import 'screens/chatbot_screen.dart';
import 'screens/success_auth_screen.dart';
import 'widgets/arena_bottom_nav_bar.dart';
import 'widgets/areno_chatbot_button.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/keep_alive_page.dart';
import 'app_navigator.dart';
import 'firebase_options.dart';
import 'services/deep_link_service.dart';
import 'services/push_notification_service.dart';
import 'services/auth_api.dart';
import 'services/session_service.dart';
import 'services/theme_service.dart';
import 'theme/app_theme.dart';
import 'package:firebase_core/firebase_core.dart';

// Catatan: ScheduleScreen dan CheckoutScreen tidak di-import di sini
// karena sudah tidak dipakai di routing statis (MaterialApp routes).

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeService.instance.load();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    debugPrint('Firebase init gagal: $e');
  }
  try {
    await PushNotificationService.init();
  } catch (e) {
    debugPrint('PushNotificationService init gagal: $e');
  }
  try {
    await DeepLinkService.instance.init();
  } catch (e) {
    debugPrint('DeepLinkService init gagal: $e');
  }
  try {
    if (await SessionService.isLoggedIn()) {
      await PushNotificationService.registerTokenIfPossible();
    }
  } catch (e) {
    debugPrint('Register FCM token startup gagal: $e');
  }
  runApp(const SportsFieldApp());
}

class SportsFieldApp extends StatelessWidget {
  const SportsFieldApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.instance.mode,
      builder: (context, mode, _) {
        return MaterialApp(
          title: 'ArenaSports',
          debugShowCheckedModeBanner: false,
          navigatorKey: appNavigatorKey,
          builder: (context, child) => AppLockGate(
            child: child ?? const SizedBox.shrink(),
          ),
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: mode,
          initialRoute: '/',
          routes: {
            '/': (context) => const SplashScreen(),
            '/login': (context) => const LoginScreen(),
            '/register': (context) => const RegisterScreen(),
            '/home': (context) => const MainNavigation(),
            // REVISI: Route /schedule, /checkout, dan /payment dihapus dari sini
            // karena sekarang menggunakan Navigator.push manual untuk mengirim data dinamis.
            '/history': (context) => const HistoryScreen(),
            '/success_auth': (context) => SuccessAuthScreen(),
            '/request-admin': (context) => RequestAdminScreen(),
            '/settings': (context) => const SettingsScreen(),
            '/change-password': (context) => const ChangePasswordScreen(),
            '/forgot-password': (context) => const ForgotPasswordScreen(),
            '/reset-password': (context) {
              final args = ModalRoute.of(context)?.settings.arguments;
              String? email;
              String? token;
              if (args is Map) {
                email = args['email']?.toString();
                token = args['token']?.toString();
              }
              return ResetPasswordScreen(initialEmail: email, initialToken: token);
            },
            '/change-pin': (context) => const ChangePinScreen(),
            '/terms': (context) => TermsScreen(),
            '/privacy': (context) => PrivacyScreen(),
            '/chatbot': (context) => const ChatbotScreen(),
          },
        );
      },
    );
  }
}

// --- Wrapper untuk Bottom Navigation ---
class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> with WidgetsBindingObserver {
  static const int _initialIndex = 0; // Default ke Beranda (Home)
  static const Duration _pageSwitchDuration = Duration(milliseconds: 320);
  static const Curve _pageSwitchCurve = Curves.easeOutCubic;

  int _index = _initialIndex;
  int? _navTargetIndex;
  late final PageController _pageController;
  late final List<Widget> _pages;
  final ValueNotifier<int> _pointRefreshSignal = ValueNotifier<int>(0);
  Offset _chatOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _verifyUserSessionRole();
    _pageController = PageController(initialPage: _initialIndex);
    _pages = [
      KeepAlivePage(
        child: HomeScreen(
          onProfileTap: _goToProfile,
          onRewardsTap: _goToRewards,
        ),
      ),
      const KeepAlivePage(child: HistoryScreen()),
      const KeepAlivePage(child: MatchScreen()),
      KeepAlivePage(child: PointScreen(refreshSignal: _pointRefreshSignal)),
      const KeepAlivePage(child: ProfileScreen()),
    ];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _pointRefreshSignal.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _verifyUserSessionRole();
    }
  }

  Future<void> _verifyUserSessionRole() async {
    try {
      if (await SessionService.isLoggedIn()) {
        await AuthApi.me();
      }
    } catch (_) {
      // Penolakan role / 401 sudah ditangani otomatis oleh AuthApi & ApiClient.
    }
  }

  void _goToProfile() {
    _onNavTap(4);
  }

  void _goToRewards() {
    _onNavTap(3);
  }

  void _onNavTap(int index) {
    if (!mounted || index == _index) return;
    setState(() => _index = index);
    _navTargetIndex = index;
    if (index == 3) _pointRefreshSignal.value++;

    // Jarak jauh: lompat langsung agar tidak ada flicker highlight
    // saat melewati halaman perantara.
    final distance = (_pageController.page?.round() ?? _index) - index;
    if (distance.abs() > 1) {
      _pageController.jumpToPage(index);
      _navTargetIndex = null;
      return;
    }

    _pageController
        .animateToPage(
          index,
          duration: _pageSwitchDuration,
          curve: _pageSwitchCurve,
        )
        .whenComplete(() {
      if (!mounted) return;
      if (_navTargetIndex == index) {
        setState(() => _navTargetIndex = null);
      }
    });
  }

  void _onPageChanged(int index) {
    if (!mounted) return;
    // Abaikan event perantara dari animasi tap; swipe manual tetap sinkron.
    if (_navTargetIndex != null && index != _navTargetIndex) return;
    if (_navTargetIndex == index) _navTargetIndex = null;
    if (index == _index) return;
    setState(() => _index = index);
    if (index == 3) _pointRefreshSignal.value++;
  }

  bool _handlePageScrollNotification(ScrollNotification notification) {
    // Jika user mulai swipe manual, lepaskan lock target animasi tap.
    if (notification is ScrollStartNotification && notification.dragDetails != null) {
      _navTargetIndex = null;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final double navReserve = 98 + (bottomInset > 0 ? bottomInset : 10.0);
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _handlePageScrollNotification,
            child: PageView(
              controller: _pageController,
              physics: const PageScrollPhysics(),
              onPageChanged: _onPageChanged,
              children: _pages,
            ),
          ),
          Positioned(
            right: (16 - _chatOffset.dx).clamp(8.0, MediaQuery.of(context).size.width - 74.0),
            bottom: (navReserve - _chatOffset.dy).clamp(8.0, MediaQuery.of(context).size.height - 160.0),
            child: GestureDetector(
              onPanUpdate: (details) {
                setState(() {
                  _chatOffset += Offset(details.delta.dx, details.delta.dy);
                });
              },
              child: ArenoChatbotButton(showGreeting: _index == 0),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: ArenaBottomNavBar(
          currentIndex: _index,
          onTap: _onNavTap,
        ),
      ),
    );
  }
}
