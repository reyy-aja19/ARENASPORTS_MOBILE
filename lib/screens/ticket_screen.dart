import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../services/api_client.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_network_image.dart';
import '../widgets/app_ui.dart';
import '../widgets/arena_refresh_indicator.dart';
import '../widgets/skeleton_loading.dart';

/// Detail booking / tiket digital dengan tampilan ticket-style.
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
              _pdfRow('Durasi', '${booking.hours} jam', font, fontBold),
              _pdfRow('Total', 'Rp ${booking.totalPrice}', font, fontBold),
              _pdfRow('Status Booking', booking.bookingStatusLabel, font, fontBold),
              _pdfRow('Status Pembayaran', booking.paymentStatusLabel, font, fontBold),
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
          pw.SizedBox(width: 100, child: pw.Text(label, style: pw.TextStyle(font: font, fontSize: 9))),
          pw.Text(': ', style: pw.TextStyle(font: font, fontSize: 9)),
          pw.Expanded(child: pw.Text(value, style: pw.TextStyle(font: fontBold, fontSize: 9))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const ArenaAppBar(
        title: 'Detail Booking',
        centerTitle: false,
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
                child: AppSurfaceCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline_rounded, color: AppColors.errorRed, size: 36),
                      const SizedBox(height: 10),
                      Text(
                        error is ApiException ? error.message : 'Tiket gagal dimuat.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () => setState(() => _future = ApiService.instance.ticket(widget.bookingId)),
                        child: const Text('Coba lagi'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final ticket = snapshot.data;
          if (ticket == null) {
            return const Center(child: Text('Tiket tidak tersedia.'));
          }

          final booking = ticket.booking;
          final status = booking.bookingStatusLabel;
          final canShowQr = booking.canShowTicket && !booking.isCancelled;

          return ArenaRefreshIndicator(
            onRefresh: () async {
              final future = ApiService.instance.ticket(widget.bookingId);
              setState(() => _future = future);
              await future;
            },
            child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppColors.border),
                    boxShadow: AppShadows.soft,
                  ),
                  child: Column(
                    children: [
                      // Header image + status
                      ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                        child: Stack(
                          children: [
                            AppNetworkImage(
                              booking.imageUrl.isNotEmpty ? booking.imageUrl : null,
                              width: double.infinity,
                              height: 170,
                              fit: BoxFit.cover,
                              fallbackIcon: Icons.sports_soccer_rounded,
                            ),
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Colors.black.withValues(alpha: 0.05), Colors.black.withValues(alpha: 0.45)],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 14,
                              left: 14,
                              child: StatusBadge.status(status),
                            ),
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 16,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    booking.venueName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    booking.courtName,
                                    style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w500),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                        child: Column(
                          children: [
                            // Booking ID
                            Row(
                              children: [
                                const Expanded(
                                  child: Text('ID Booking', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                ),
                                Text(booking.bookingCode, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: () async {
                                    final messenger = ScaffoldMessenger.of(context);
                                    await Clipboard.setData(ClipboardData(text: booking.bookingCode));
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      const SnackBar(content: Text('Kode booking disalin')),
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(Icons.copy_rounded, size: 16, color: AppColors.primary),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            _dashedDivider(),
                            const SizedBox(height: 16),

                            // QR / status
                            if (canShowQr) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Image.network(
                                  'https://api.qrserver.com/v1/create-qr-code/?size=220x220&data=${Uri.encodeComponent(ticket.qrPayload)}',
                                  width: 180,
                                  height: 180,
                                  errorBuilder: (context, error, stackTrace) => const SizedBox(
                                    width: 180, height: 180,
                                    child: Icon(Icons.qr_code_2_rounded, size: 110, color: AppColors.textSecondary),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              const Text('KODE TIKET', style: TextStyle(fontSize: 10.5, letterSpacing: 1.4, color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              SelectableText(
                                ticket.ticketCode,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 2, color: AppColors.primary),
                              ),
                              const SizedBox(height: 16),
                              _dashedDivider(),
                              const SizedBox(height: 16),
                            ] else ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAF9),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      booking.isCancelled ? Icons.cancel_outlined : Icons.info_outline_rounded,
                                      color: booking.isCancelled ? AppColors.errorRed : AppColors.textSecondary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        booking.isCancelled
                                            ? 'QR tiket tidak tersedia karena booking dibatalkan/kedaluwarsa.'
                                            : 'QR tiket akan tersedia setelah pembayaran dikonfirmasi.',
                                        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _dashedDivider(),
                              const SizedBox(height: 16),
                            ],

                            _infoRow(Icons.calendar_today_outlined, 'Tanggal', booking.bookingDate),
                            _infoRow(Icons.access_time_rounded, 'Jam Main', booking.timeLabel),
                            _infoRow(Icons.timelapse_rounded, 'Durasi', '${booking.hours} jam${booking.bonusHours > 0 ? ' (+${booking.bonusHours} bonus)' : ''}'),
                            _infoRow(Icons.payments_outlined, 'Metode Pembayaran', booking.paymentMethod),
                            _infoRow(Icons.receipt_long_outlined, 'Total Pembayaran', 'Rp ${booking.totalPrice}'),
                            _infoRow(Icons.verified_outlined, 'Status Pembayaran', booking.paymentStatusLabel),
                            _infoRow(Icons.info_outline_rounded, 'Status Booking', booking.bookingStatusLabel),

                            if (booking.discountAmount > 0) ...[
                              const SizedBox(height: 4),
                              _infoRow(Icons.local_offer_outlined, 'Diskon', '-Rp ${booking.discountAmount}'),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  canShowQr
                      ? 'Tunjukkan QR/kode tiket ini ke admin venue saat check-in.'
                      : 'Simpan detail booking ini. Gunakan menu di Riwayat Booking untuk tindakan lanjutan.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.5),
                ),
                if (canShowQr) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _savingTicket ? null : () => _saveTicket(ticket),
                      icon: _savingTicket
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.share_outlined),
                      label: Text(_savingTicket ? 'Menyiapkan...' : 'Bagikan / Simpan Tiket'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
        },
      ),
    );
  }

  Widget _dashedDivider() {
    return Row(
      children: List.generate(
        30,
        (i) => Expanded(
          child: Container(
            height: 1,
            color: i.isEven ? const Color(0xFFD9E2DD) : Colors.transparent,
          ),
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          SizedBox(
            width: 120,
            child: Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

