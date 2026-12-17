import 'package:flutter_test/flutter_test.dart';

import 'package:penyewaan_lapangan/models/match_model.dart';

MatchModel _match({
  String status = 'Open',
  int capacity = 10,
  int joined = 0,
  String date = '2099-01-01',
  String start = '18:00',
  String end = '20:00',
  Map<String, dynamic> extra = const {},
}) {
  return MatchModel.fromJson({
    'id': 1,
    'title': 'Test Match',
    'jenis': 'Futsal',
    'tanggal': date,
    'start_time': start,
    'end_time': end,
    'jumlah_pemain': capacity,
    'jumlah_bergabung': joined,
    'status': status,
    ...extra,
  });
}

void main() {
  group('MatchModel status', () {
    final now = DateTime(2026, 6, 1, 12);

    test('Mencari Pemain when slots remain more than 2', () {
      final match = _match(capacity: 10, joined: 3, date: '2026-06-02');
      expect(match.displayStatusAt(now), 'Mencari Pemain');
    });

    test('Hampir Penuh when 1-2 slots remain', () {
      final match = _match(capacity: 10, joined: 8, date: '2026-06-02');
      expect(match.isAlmostFullByQuota, isTrue);
      expect(match.displayStatusAt(now), 'Hampir Penuh');
    });

    test('Penuh when quota reached', () {
      final match = _match(capacity: 10, joined: 10, date: '2026-06-02');
      expect(match.isFullByQuota, isTrue);
      expect(match.displayStatusAt(now), 'Penuh');
    });

    test('Berlangsung while match is running', () {
      final match = _match(
        capacity: 10,
        joined: 4,
        date: '2026-06-01',
        start: '11:00',
        end: '13:00',
      );
      expect(match.displayStatusAt(now), 'Berlangsung');
    });

    test('Selesai after end time', () {
      final match = _match(
        capacity: 10,
        joined: 4,
        date: '2026-06-01',
        start: '09:00',
        end: '10:00',
      );
      expect(match.displayStatusAt(now), 'Selesai');
    });
  });

  test('posterUrl prioritizes uploaded cover over venue image', () {
    final match = _match(
      extra: {
        'image_url': 'https://example.com/venue.jpg',
        'cover_image_url': 'https://example.com/poster.jpg',
      },
    );
    expect(match.posterUrl, 'https://example.com/poster.jpg');
  });

  test('posterUrl falls back to image_url when cover is empty', () {
    final match = _match(
      extra: {
        'image_url': 'https://example.com/venue.jpg',
        'cover_image_url': '',
      },
    );
    expect(match.posterUrl, 'https://example.com/venue.jpg');
  });

  test('parses contact whatsapp when provided and empty when null', () {
    final withPhone = _match(
      extra: {'contact_whatsapp': '081234567890'},
    );
    expect(withPhone.contactWhatsapp, '081234567890');

    final withoutPhone = _match(
      extra: {'contact_whatsapp': null, 'contact_phone': null},
    );
    expect(withoutPhone.contactWhatsapp, isEmpty);
    expect(withoutPhone.contactPhone, isEmpty);
  });
}
