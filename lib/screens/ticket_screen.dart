import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../services/api_client.dart';
import '../services/api_service.dart';
import '../widgets/skeleton_loading.dart';

/// Tiket digital booking: menampilkan kode booking yang dipindai admin venue.
class TicketScreen extends StatefulWidget {
  const TicketScreen({super.key, required this.bookingId});

  final int bookingId;

  @override
  State<TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends State<TicketScreen> {
  late Future<TicketData> _future;
  bool _savingTicket = false;

  @override
  void initState() {
    super.initState();
    _future = ApiService.instance.ticket(widget.bookingId);
  }

  Future<void> _saveTicket(TicketData ticket) async {
    if (_savingTicket) return;
    setState(() => _savingTicket = true);
    try {
      final booking = ticket.booking;
      final qrUrl = 'https://api.qrserver.com/v1/create-qr-code/?size=300x300&data=${Uri.encodeComponent(ticket.qrPayload)}';
      pw.ImageProvider? qrImage;
      try {
        final resp = await http.get(Uri.parse(qrUrl)).timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          qrImage = pw.MemoryImage(resp.bodyBytes);
        }
      } catch (_) {}

      final doc = pw.Document();
      final font = await PdfGoogleFonts.nunitoSansRegular();
      final fontBold = await PdfGoogleFonts.nunitoSansBold();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a5,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Center(child: pw.Text('TIKET BOOKING', style: pw.TextStyle(font: fontBold, fontSize: 18))),
              pw.SizedBox(height: 4),
              pw.Center(child: pw.Text('Bukti check-in ArenaSports', style: pw.TextStyle(font: font, fontSize: 10))),
              pw.SizedBox(height: 16),
              if (qrImage != null) pw.Center(child: pw.Image(qrImage, width: 160, height: 160)),
              if (qrImage != null) pw.SizedBox(height: 10),
              pw.Center(child: pw.Text(ticket.ticketCode, style: pw.TextStyle(font: fontBold, fontSize: 16, letterSpacing: 1.5))),
              pw.SizedBox(height: 14),
              pw.Divider(),
              _pdfRow('Kode Booking', booking.bookingCode, font, fontBold),
              _pdfRow('Venue', booking.venueName, font, fontBold),
              _pdfRow('Lapangan', booking.courtName, font, fontBold),
              _pdfRow('Tanggal', booking.bookingDate, font, fontBold),
              _pdfRow('Jam', booking.timeLabel, font, fontBold),
              if (booking.hasPromo) _pdfRow('Promo', booking.promoLabel, font, fontBold),
              if (booking.discountAmount > 0) _pdfRow('Diskon', '-Rp ${booking.discountAmount}', font, fontBold),
              if (booking.bonusHours > 0) _pdfRow('Bonus Jam', 'Gratis +${booking.bonusHours} jam', font, fontBold),
              _pdfRow('Total', 'Rp ${booking.totalPrice}', font, fontBold),
              _pdfRow('Status Booking', booking.bookingStatusLabel, font, fontBold),
              pw.SizedBox(height: 12),
              pw.Text(
                'Tunjukkan tiket ini saat check-in di venue. Untuk bukti pembayaran, gunakan menu Cetak Struk di riwayat booking.',
                style: pw.TextStyle(font: font, fontSize: 8),
                textAlign: pw.TextAlign.center,
              ),
            ],
          ),
        ),
      );
      await Printing.sharePdf(bytes: await doc.save(), filename: 'tiket-booking-${booking.id}.pdf');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menyimpan tiket: $e')));
    } finally {
      if (mounted) setState(() => _savingTicket = false);
    }
  }

  pw.Widget _pdfRow(String label, String value, pw.Font font, pw.Font fontBold) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(width: 90, child: pw.Text(label, style: pw.TextStyle(font: font, fontSize: 9))),
          pw.Text(': ', style: pw.TextStyle(font: font, fontSize: 9)),
          pw.Expanded(child: pw.Text(value, style: pw.TextStyle(font: fontBold, fontSize: 9))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F6),
      appBar: AppBar(
        title: const Text(
          'Tiket Booking',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: Color(0xFF1E293B),
          ),
        ),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1E293B),
        elevation: 0,
        centerTitle: true,
      ),
      body: FutureBuilder<TicketData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const DetailPageSkeleton();
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error is ApiException
                      ? error.message
                      : 'Tiket gagal dimuat: $error',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final ticket = snapshot.data;
          if (ticket == null) {
            return const Center(child: Text('Tiket tidak tersedia.'));
          }

          final booking = ticket.booking;
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF00A32A), Color(0xFF0D8540)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                        ),
                        child: Column(
                          children: [
                            const Icon(Icons.confirmation_number_rounded, size: 40, color: Colors.white),
                            const SizedBox(height: 8),
                            Text(
                              booking.venueName,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                            const SizedBox(height: 2),
                            Text(booking.courtName, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Image.network(
                                'https://api.qrserver.com/v1/create-qr-code/?size=220x220&data=${Uri.encodeComponent(ticket.qrPayload)}',
                                width: 190,
                                height: 190,
                                errorBuilder: (context, error, stackTrace) => const SizedBox(
                                  width: 190,
                                  height: 190,
                                  child: Icon(Icons.qr_code_2, size: 120, color: Color(0xFF64748B)),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'KODE TIKET RESMI',
                              style: TextStyle(fontSize: 11, letterSpacing: 1.5, color: Color(0xFF94A3B8), fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              ticket.ticketCode,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2.5, color: Color(0xFF00A32A)),
                            ),
                            const SizedBox(height: 16),
                            const Divider(height: 1, color: Color(0xFFE2E8F0)),
                            const SizedBox(height: 16),
                            _row(Icons.confirmation_number_outlined, booking.bookingCode),
                            _row(Icons.calendar_today_outlined, booking.bookingDate),
                            _row(Icons.access_time_outlined, booking.timeLabel),
                            _row(Icons.payments_outlined, 'Rp ${booking.totalPrice}'),
                            _row(Icons.info_outline, booking.bookingStatusLabel),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Tiket ini untuk check-in di venue. Tunjukkan QR/kode tiket ini ke admin venue saat datang. '
                  'Untuk bukti pembayaran, buka menu Cetak Struk di riwayat booking.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _savingTicket ? null : () => _saveTicket(ticket),
                    icon: _savingTicket
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.share_outlined),
                    label: Text(_savingTicket ? 'Menyiapkan Tiket...' : 'Bagikan / Simpan Tiket'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF00A32A),
                      side: const BorderSide(color: Color(0xFF00A32A)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _row(IconData icon, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
