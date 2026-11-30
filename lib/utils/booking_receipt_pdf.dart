import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/booking_model.dart';
import 'currency_format.dart';

class BookingReceiptPdf {
  static Future<void> preview(BookingModel booking, {String? customerName}) async {
    final doc = await _build(booking, customerName: customerName);
    await Printing.layoutPdf(
      name: 'struk-booking-${booking.id}.pdf',
      onLayout: (format) async => doc.save(),
    );
  }

  static Future<pw.Document> _build(BookingModel booking, {String? customerName}) async {
    final doc = pw.Document();
    final font = await PdfGoogleFonts.courierPrimeRegular();
    final fontBold = await PdfGoogleFonts.courierPrimeBold();
    final now = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    final payment = booking.payment;
    final isExtension = payment?.bookingExtensionId != null;
    final paidStatuses = const {'lunas', 'settlement', 'capture', 'success', 'paid', 'selesai'};
    // Pembayaran perpanjangan tidak boleh ikut status booking induk.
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

    final pageFormat = PdfPageFormat(
      80 * PdfPageFormat.mm,
      double.infinity,
      marginAll: 4 * PdfPageFormat.mm,
    );

    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Center(
                child: pw.Text(
                  'ARENASPORTS',
                  style: pw.TextStyle(font: fontBold, fontSize: 14, letterSpacing: 1),
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Center(
                child: pw.Text(
                  receiptTitle,
                  style: pw.TextStyle(font: fontBold, fontSize: 9),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Center(
                child: pw.Text(
                  'No. $receiptNumber',
                  style: pw.TextStyle(font: font, fontSize: 8),
                ),
              ),
              pw.Center(
                child: pw.Text(
                  'Booking #${booking.id}${isExtension ? ' (Perpanjangan)' : ''}',
                  style: pw.TextStyle(font: font, fontSize: 8),
                ),
              ),
              pw.SizedBox(height: 6),
              _dash(font),
              _line('Tanggal Cetak', now, font, fontBold),
              _line('Tgl Bayar', paidAtLabel, font, fontBold),
              _line('Status', statusText, font, fontBold),
              _dash(font),
              _line('Pemesan', customer, font, fontBold),
              _line('Venue', booking.venueName, font, fontBold),
              _line('Lapangan', booking.courtName, font, fontBold),
              if (booking.venueAddress.isNotEmpty) _line('Alamat', booking.venueAddress, font, fontBold),
              _dash(font),
              _line('Tgl Booking', booking.bookingDate, font, fontBold),
              _line('Waktu', timeLabel, font, fontBold),
              _line('Durasi', '$hours jam', font, fontBold),
              _line('Metode', method, font, fontBold),
              if (isExtension) _line('Jenis', 'PERPANJANGAN', font, fontBold),
              _dash(font),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Text('TOTAL', style: pw.TextStyle(font: fontBold, fontSize: 10)),
                  ),
                  pw.Text(
                    formatRupiah(amount),
                    style: pw.TextStyle(font: fontBold, fontSize: 10),
                  ),
                ],
              ),
              pw.SizedBox(height: 4),
              pw.Center(
                child: pw.Text(
                  '*** $statusText ***',
                  style: pw.TextStyle(font: fontBold, fontSize: 9),
                ),
              ),
              _dash(font),
              pw.Center(
                child: pw.Text(
                  'Terima kasih',
                  style: pw.TextStyle(font: fontBold, fontSize: 9),
                ),
              ),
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
        },
      ),
    );

    return doc;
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

  static pw.Widget _line(String label, String value, pw.Font font, pw.Font fontBold) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 22 * PdfPageFormat.mm,
            child: pw.Text(label, style: pw.TextStyle(font: font, fontSize: 7.5)),
          ),
          pw.Text(': ', style: pw.TextStyle(font: font, fontSize: 7.5)),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(font: fontBold, fontSize: 7.5),
              textAlign: pw.TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}
