import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';

import '../app_navigator.dart';

class DeepLinkService {
  DeepLinkService._();

  static final DeepLinkService instance = DeepLinkService._();

  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _sub;
  bool _initialized = false;
  String? _lastHandled;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        _handleUri(initialUri);
      }
    } catch (_) {}

    _sub = _appLinks.uriLinkStream.listen(
      _handleUri,
      onError: (_) {},
    );
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
    _initialized = false;
  }

  void _handleUri(Uri uri) {
    final target = _parseResetPasswordUri(uri);
    if (target == null) return;

    final key = '${target.email}|${target.token}';
    if (_lastHandled == key) return;
    _lastHandled = key;

    _navigateToReset(target, attemptsLeft: 20);
  }

  void _navigateToReset(_ResetPasswordTarget target, {required int attemptsLeft}) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final nav = appNavigatorKey.currentState;
      if (nav == null) {
        if (attemptsLeft <= 0) return;
        await Future<void>.delayed(const Duration(milliseconds: 300));
        _navigateToReset(target, attemptsLeft: attemptsLeft - 1);
        return;
      }
      nav.pushNamedAndRemoveUntil(
        '/reset-password',
        (route) => false,
        arguments: {
          'email': target.email,
          'token': target.token,
        },
      );
    });
  }

  _ResetPasswordTarget? _parseResetPasswordUri(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();

    // Support: arenasports://reset-password?token=...&email=...
    //          https://domain/reset-password/{token}?email=...
    //          https://domain/api/... not expected, but be defensive.
    final resetIndex = segments.indexOf('reset-password');
    final hasResetPath = resetIndex != -1;
    final hasResetHost = uri.host == 'reset-password';

    if (!hasResetPath && !hasResetHost) return null;

    String token = (uri.queryParameters['token'] ?? '').trim();
    final email = (uri.queryParameters['email'] ?? '').trim().toLowerCase();

    if (token.isEmpty && hasResetPath && resetIndex + 1 < segments.length) {
      token = segments[resetIndex + 1].trim();
    }

    // Also support custom scheme where token might be in path: arenasports://reset-password/<token>
    if (token.isEmpty && hasResetHost && segments.isNotEmpty) {
      token = segments.first.trim();
    }

    if (token.isEmpty || email.isEmpty) return null;
    return _ResetPasswordTarget(email: email, token: token);
  }
}

class _ResetPasswordTarget {
  final String email;
  final String token;
  const _ResetPasswordTarget({required this.email, required this.token});
}
