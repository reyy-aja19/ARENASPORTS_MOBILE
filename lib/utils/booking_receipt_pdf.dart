import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/booking_model.dart';
import 'currency_format.dart';

enum ReceiptPaperSize { thermal58, thermal80, a4 }

extension ReceiptPaperSizeX on ReceiptPaperSize {
  String get label => switch (this) {
        ReceiptPaperSize.thermal58 => 'Thermal 58mm',
        ReceiptPaperSize.thermal80 => 'Thermal 80mm',
        ReceiptPaperSize.a4 => 'A4',
      };

  PdfPageFormat get pageFormat => switch (this) {
        ReceiptPaperSize.thermal58 => PdfPageFormat(58 * PdfPageFormat.mm, double.infinity, marginAll: 3 * PdfPageFormat.mm),
        ReceiptPaperSize.thermal80 => PdfPageFormat(80 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm),
        ReceiptPaperSize.a4 => PdfPageFormat.a4,
      };
}

class BookingReceiptPdf {
  static Future<void> preview(
    BookingModel booking, {
    String? customerName,
    ReceiptPaperSize paperSize = ReceiptPaperSize.thermal80,
  }) async {
    final doc = await _build(booking, customerName: customerName, paperSize: paperSize);
    await Printing.layoutPdf(
      name: _fileName(booking),
      onLayout: (format) async => doc.save(),
    );
  }

  static Future<void> share(
    BookingModel booking, {
    String? customerName,
    ReceiptPaperSize paperSize = ReceiptPaperSize.thermal80,
  }) async {
    final doc = await _build(booking, customerName: customerName, paperSize: paperSize);
    await Printing.sharePdf(bytes: await doc.save(), filename: _fileName(booking));
  }

  static Future<void> showOptions(
    BuildContext context,
    BookingModel booking, {
    String? customerName,
  }) async {
    ReceiptPaperSize selected = ReceiptPaperSize.thermal80;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> run(Future<void> Function() action) async {
              Navigator.pop(sheetContext);
              await action();
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Cetak / Simpan Struk', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text('Pilih ukuran kertas lalu cetak atau simpan PDF.', style: TextStyle(color: Colors.grey.shade700)),
                    const SizedBox(height: 14),
                    for (final size in ReceiptPaperSize.values)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          selected == size ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                          color: selected == size ? const Color(0xFF00A32A) : Colors.grey,
                        ),
                        title: Text(size.label),
                        onTap: () => setSheetState(() => selected = size),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => run(() => share(booking, customerName: customerName, paperSize: selected)),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            label: const Text('Simpan PDF'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => run(() => preview(booking, customerName: customerName, paperSize: selected)),
                            icon: const Icon(Icons.print_outlined),
                            label: const Text('Cetak'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF00A32A),
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  static String _fileName(BookingModel booking) => 'struk-booking-${booking.id}.pdf';

  static Future<pw.Document> _build(
    BookingModel booking, {
    String? customerName,
    required ReceiptPaperSize paperSize,
  }) async {
    final doc = pw.Document();
    final font = await PdfGoogleFonts.courierPrimeRegular();
    final fontBold = await PdfGoogleFonts.courierPrimeBold();
    final now = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    final payment = booking.payment;
    final isExtension = payment?.bookingExtensionId != null;
    final paidStatuses = const {'lunas', 'settlement', 'capture', 'success', 'paid', 'selesai'};
    var isPaid = paidStatuses.contains((payment?.status ?? '').toLowerCase());
    if (!isExtension && !isPaid) {
      isPaid = paidStatuses.contains(booking.effectiveStatus.toLowerCase());
    }

    BookingExtensionModel? extension;
    if (isExtension) {
      for (final item in booking.extensions) {
        if (item.id == payment?.bookingExtensionId) {
          extension = item;
          break;
        }
      }
    }

    final timeLabel = isExtension && extension != null
        ? '${extension.previousEndTime} - ${extension.newEndTime}'
        : booking.timeLabel;
    final hours = isExtension && extension != null ? extension.hours : booking.hours;
    final amount = isExtension && extension != null ? extension.amount : (payment?.amount ?? booking.totalPrice);

    final methodRaw = (payment?.method ?? booking.paymentMethod).toLowerCase().trim();
    final method = switch (methodRaw) {
      'cash' => 'CASH / TUNAI',
      'midtrans' => 'MIDTRANS',
      _ => methodRaw.toUpperCase(),
    };

    final receiptNumber = (payment?.transactionId ?? '').trim().isNotEmpty
        ? payment!.transactionId!.trim()
        : '${isExtension ? 'EXT-' : 'PAY-'}${(payment?.id ?? booking.id).toString().padLeft(8, '0')}';
    final receiptTitle = isPaid ? 'STRUK BUKTI PEMBAYARAN' : 'BUKTI PEMESANAN';
    final statusText = isPaid ? 'LUNAS' : 'BELUM LUNAS';
    final paidAt = payment?.paidAt;
    final paidAtLabel = paidAt != null ? DateFormat('dd/MM/yyyy HH:mm').format(paidAt) : '-';
    final customer = (customerName ?? '').trim().isNotEmpty ? customerName!.trim() : '-';

    final section1 = <MapEntry<String, String>>[
      MapEntry('Tanggal Cetak', now),
      MapEntry('Tgl Bayar', paidAtLabel),
      MapEntry('Status', statusText),
    ];
    final section2 = <MapEntry<String, String>>[
      MapEntry('Pemesan', customer),
      MapEntry('Venue', booking.venueName),
      MapEntry('Lapangan', booking.courtName),
      if (booking.venueAddress.isNotEmpty) MapEntry('Alamat', booking.venueAddress),
    ];
    final section3 = <MapEntry<String, String>>[
      MapEntry('Tgl Booking', booking.bookingDate),
      MapEntry('Waktu', timeLabel),
      MapEntry('Durasi', '$hours jam'),
      MapEntry('Metode', method),
      if (isExtension) const MapEntry('Jenis', 'PERPANJANGAN'),
    ];

    doc.addPage(
      pw.Page(
        pageFormat: paperSize.pageFormat,
        margin: paperSize == ReceiptPaperSize.a4
            ? const pw.EdgeInsets.all(24)
            : pw.EdgeInsets.all(paperSize == ReceiptPaperSize.thermal58 ? 3 * PdfPageFormat.mm : 4 * PdfPageFormat.mm),
        build: (context) {
          if (paperSize == ReceiptPaperSize.a4) {
            return _buildA4(
              font: font,
              fontBold: fontBold,
              receiptTitle: receiptTitle,
              receiptNumber: receiptNumber,
              booking: booking,
              isExtension: isExtension,
              statusText: statusText,
              isPaid: isPaid,
              amount: amount,
              section1: section1,
              section2: section2,
              section3: section3,
            );
          }
          return _buildThermal(
            font: font,
            fontBold: fontBold,
            receiptTitle: receiptTitle,
            receiptNumber: receiptNumber,
            booking: booking,
            isExtension: isExtension,
            statusText: statusText,
            isPaid: isPaid,
            amount: amount,
            section1: section1,
            section2: section2,
            section3: section3,
          );
        },
      ),
    );

    return doc;
  }

  static pw.Widget _buildThermal({
    required pw.Font font,
    required pw.Font fontBold,
    required String receiptTitle,
    required String receiptNumber,
    required BookingModel booking,
    required bool isExtension,
    required String statusText,
    required bool isPaid,
    required int amount,
    required List<MapEntry<String, String>> section1,
    required List<MapEntry<String, String>> section2,
    required List<MapEntry<String, String>> section3,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Center(child: pw.Text('ARENASPORTS', style: pw.TextStyle(font: fontBold, fontSize: 14, letterSpacing: 1))),
        pw.SizedBox(height: 2),
        pw.Center(child: pw.Text(receiptTitle, style: pw.TextStyle(font: fontBold, fontSize: 9), textAlign: pw.TextAlign.center)),
        pw.SizedBox(height: 2),
        pw.Center(child: pw.Text('No. $receiptNumber', style: pw.TextStyle(font: font, fontSize: 8))),
        pw.Center(child: pw.Text('Booking #${booking.id}${isExtension ? ' (Perpanjangan)' : ''}', style: pw.TextStyle(font: font, fontSize: 8))),
        pw.SizedBox(height: 6),
        _dash(font),
        for (final item in section1) _line(item.key, item.value, font, fontBold),
        _dash(font),
        for (final item in section2) _line(item.key, item.value, font, fontBold),
        _dash(font),
        for (final item in section3) _line(item.key, item.value, font, fontBold),
        _dash(font),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: pw.Text('TOTAL', style: pw.TextStyle(font: fontBold, fontSize: 10))),
            pw.Text(formatRupiah(amount), style: pw.TextStyle(font: fontBold, fontSize: 10)),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Center(child: pw.Text('*** $statusText ***', style: pw.TextStyle(font: fontBold, fontSize: 9))),
        _dash(font),
        pw.Center(child: pw.Text('Terima kasih', style: pw.TextStyle(font: fontBold, fontSize: 9))),
        pw.Center(
          child: pw.Text(
            isPaid
                ? 'Simpan struk ini sebagai bukti booking/pembayaran.'
                : 'Struk pembayaran diterbitkan otomatis setelah pembayaran dikonfirmasi lunas.',
            style: pw.TextStyle(font: font, fontSize: 7),
            textAlign: pw.TextAlign.center,
          ),
        ),
        pw.SizedBox(height: 8),
      ],
    );
  }

  static pw.Widget _buildA4({
    required pw.Font font,
    required pw.Font fontBold,
    required String receiptTitle,
    required String receiptNumber,
    required BookingModel booking,
    required bool isExtension,
    required String statusText,
    required bool isPaid,
    required int amount,
    required List<MapEntry<String, String>> section1,
    required List<MapEntry<String, String>> section2,
    required List<MapEntry<String, String>> section3,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text('ARENASPORTS', style: pw.TextStyle(font: fontBold, fontSize: 22)),
        pw.SizedBox(height: 4),
        pw.Text(receiptTitle, style: pw.TextStyle(font: fontBold, fontSize: 12)),
        pw.SizedBox(height: 4),
        pw.Text('No. $receiptNumber', style: pw.TextStyle(font: font, fontSize: 10)),
        pw.Text('Booking #${booking.id}${isExtension ? ' (Perpanjangan)' : ''}', style: pw.TextStyle(font: font, fontSize: 10)),
        pw.SizedBox(height: 12),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400)),
          child: pw.Column(children: [
            for (final item in section1) _line(item.key, item.value, font, fontBold, labelWidth: 40 * PdfPageFormat.mm, fontSize: 10),
            pw.Divider(color: PdfColors.grey400, height: 10),
            for (final item in section2) _line(item.key, item.value, font, fontBold, labelWidth: 40 * PdfPageFormat.mm, fontSize: 10),
            pw.Divider(color: PdfColors.grey400, height: 10),
            for (final item in section3) _line(item.key, item.value, font, fontBold, labelWidth: 40 * PdfPageFormat.mm, fontSize: 10),
          ]),
        ),
        pw.SizedBox(height: 12),
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(color: PdfColors.grey100, border: pw.Border.all(color: PdfColors.grey400)),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('TOTAL', style: pw.TextStyle(font: fontBold, fontSize: 14)),
              pw.Text(formatRupiah(amount), style: pw.TextStyle(font: fontBold, fontSize: 14)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Center(child: pw.Text('*** $statusText ***', style: pw.TextStyle(font: fontBold, fontSize: 12))),
        pw.SizedBox(height: 12),
        pw.Text(
          isPaid
              ? 'Simpan dokumen ini sebagai bukti booking/pembayaran.'
              : 'Dokumen ini adalah bukti pemesanan. Bukti pembayaran diterbitkan setelah pembayaran dikonfirmasi lunas.',
          style: pw.TextStyle(font: font, fontSize: 10),
        ),
      ],
    );
  }

  static pw.Widget _dash(pw.Font font) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Text(
        '----------------------------------------',
        style: pw.TextStyle(font: font, fontSize: 7),
        textAlign: pw.TextAlign.center,
      ),
    );
  }

  static pw.Widget _line(
    String label,
    String value,
    pw.Font font,
    pw.Font fontBold, {
    double? labelWidth,
    double fontSize = 7.5,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(width: labelWidth ?? 22 * PdfPageFormat.mm, child: pw.Text(label, style: pw.TextStyle(font: font, fontSize: fontSize))),
          pw.Text(': ', style: pw.TextStyle(font: font, fontSize: fontSize)),
          pw.Expanded(child: pw.Text(value, style: pw.TextStyle(font: fontBold, fontSize: fontSize), textAlign: pw.TextAlign.right)),
        ],
      ),
    );
  }
}
