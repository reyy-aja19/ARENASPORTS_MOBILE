// Smoke test dasar untuk aplikasi ARENASPORTS.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penyewaan_lapangan/screens/login_screen.dart';
import 'package:penyewaan_lapangan/screens/match_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
          switch (call.method) {
            case 'read':
              return null;
            case 'containsKey':
              return false;
            case 'readAll':
              return <String, String>{};
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  testWidgets('login screen menampilkan form login', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.pump();
    await tester.pump();

    expect(find.text('ARENASPORTS'), findsOneWidget);
    expect(find.text('Email / No. HP'), findsOneWidget);
    expect(find.text('Masukkan Password'), findsOneWidget);
    expect(find.text('LOGIN'), findsOneWidget);
  });

  testWidgets('guest dapat membuka halaman event tanpa peringatan mode tamu', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MatchScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Guest tetap bisa masuk dan melihat daftar event.
    expect(find.text('Event'), findsOneWidget);
    expect(find.text('Open Match'), findsWidgets);
    // Tidak ada banner/alert mode tamu yang mengganggu.
    expect(find.textContaining('Mode tamu'), findsNothing);

    // Lepas widget agar Timer periodik layar dibersihkan.
    await tester.pumpWidget(const SizedBox());
  });
}
