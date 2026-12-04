import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/qr_code.dart';

class QrPrintService {
  static const _green = '#176B45';
  static const _lightGreen = '#EAF4EE';
  static const _borderGreen = '#CFE2D6';

  static Future<void> printOrSaveQr({
    required List<QrCodeModel> qrs,
    required String companyName,
    String? companyLogoUrl,
  }) async {
    if (qrs.isEmpty || qrs.length > 4) {
      throw ArgumentError('Selecione entre 1 e 4 QR Codes para imprimir.');
    }

    final pdf = pw.Document();
    final brandBytes = (await rootBundle.load('assets/images/plim_logo.png'))
        .buffer
        .asUint8List();
    final brandImage = pw.MemoryImage(brandBytes);
    pw.MemoryImage? companyImage;
    final logoUrl = companyLogoUrl?.trim() ?? '';
    if (logoUrl.isNotEmpty) {
      try {
        final response = await http
            .get(Uri.parse(logoUrl))
            .timeout(const Duration(seconds: 8));
        if (response.statusCode >= 200 && response.statusCode < 300) {
          companyImage = pw.MemoryImage(response.bodyBytes);
        }
      } catch (_) {}
    }

    pw.Widget companyMark({required double logoSize, required double nameSize}) {
      return pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          if (companyImage != null)
            pw.Container(
              width: logoSize,
              height: logoSize,
              decoration: const pw.BoxDecoration(shape: pw.BoxShape.circle),
              child: pw.ClipOval(
                child: pw.Image(companyImage!, fit: pw.BoxFit.cover),
              ),
            )
          else
            pw.Container(
              width: logoSize,
              height: logoSize,
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex(_lightGreen),
                shape: pw.BoxShape.circle,
              ),
              child: pw.Center(
                child: pw.Text(
                  companyName.isNotEmpty ? companyName[0].toUpperCase() : 'E',
                  style: pw.TextStyle(
                    fontSize: logoSize * .48,
                    color: PdfColor.fromHex(_green),
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ),
          pw.SizedBox(height: 4),
          pw.Text(
            companyName,
            textAlign: pw.TextAlign.center,
            maxLines: 2,
            style: pw.TextStyle(
              fontSize: nameSize,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromHex('#202820'),
            ),
          ),
        ],
      );
    }

    pw.Widget plimMark({required double logoSize, required double fontSize}) {
      return pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.Image(brandImage, width: logoSize, height: logoSize),
          pw.SizedBox(width: 6),
          pw.Text(
            'Plim',
            style: pw.TextStyle(
              fontSize: fontSize,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromHex(_green),
            ),
          ),
        ],
      );
    }

    pw.Widget pointsLabel(int points, {required double fontSize}) {
      return pw.Container(
        padding: pw.EdgeInsets.symmetric(
          horizontal: fontSize * .95,
          vertical: fontSize * .42,
        ),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromHex(_green),
          borderRadius: pw.BorderRadius.circular(30),
        ),
        child: pw.Text(
          '$points PONTOS',
          style: pw.TextStyle(
            fontSize: fontSize,
            color: PdfColors.white,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      );
    }

    // Um único código recebe uma composição exclusiva e ocupa toda a folha.
    pw.Widget singleArtwork(QrCodeModel qr) {
      return pw.Container(
        width: double.infinity,
        height: double.infinity,
        padding: const pw.EdgeInsets.symmetric(horizontal: 30, vertical: 24),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(
            color: PdfColor.fromHex(_borderGreen),
            width: 3,
          ),
          borderRadius: pw.BorderRadius.circular(22),
        ),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            plimMark(logoSize: 54, fontSize: 32),
            companyMark(logoSize: 104, nameSize: 25),
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: 'plim-static-pay:${qr.code}',
              width: 300,
              height: 300,
            ),
            pointsLabel(qr.points, fontSize: 25),
            pw.Text(
              'Escaneie o QR Code, informe o valor da compra e conclua o pagamento pelo app.',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                fontSize: 15,
                color: PdfColor.fromHex('#555555'),
              ),
            ),
          ],
        ),
      );
    }

    // Em impressões múltiplas, os códigos compartilham uma única arte,
    // aproveitando a área útil da folha sem cartões com grandes espaços vazios.
    pw.Widget multiCard(QrCodeModel qr, {required double qrSize}) {
      return pw.Container(
        width: double.infinity,
        height: double.infinity,
        padding: const pw.EdgeInsets.all(7),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(
            color: PdfColor.fromHex(_borderGreen),
            width: 1.2,
          ),
          borderRadius: pw.BorderRadius.circular(12),
        ),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            plimMark(logoSize: 24, fontSize: 16),
            companyMark(logoSize: 34, nameSize: 11),
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: 'plim-static-pay:${qr.code}',
              width: qrSize,
              height: qrSize,
            ),
            pointsLabel(qr.points, fontSize: 13),
            pw.Text(
              'Escaneie e informe o valor da compra no app.',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                fontSize: 8,
                color: PdfColor.fromHex('#555555'),
              ),
            ),
          ],
        ),
      );
    }

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.all(qrs.length == 1 ? 18 : 14),
        build: (context) {
          if (qrs.length == 1) return singleArtwork(qrs.single);

          if (qrs.length == 2) {
            return pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Expanded(child: multiCard(qrs[0], qrSize: 205)),
                pw.SizedBox(width: 8),
                pw.Expanded(child: multiCard(qrs[1], qrSize: 205)),
              ],
            );
          }

          final topRow = pw.Expanded(
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Expanded(child: multiCard(qrs[0], qrSize: 150)),
                pw.SizedBox(width: 8),
                pw.Expanded(child: multiCard(qrs[1], qrSize: 150)),
              ],
            ),
          );

          if (qrs.length == 3) {
            return pw.Column(
              children: [
                topRow,
                pw.SizedBox(height: 8),
                pw.Expanded(
                  child: pw.Row(
                    children: [
                      pw.Expanded(flex: 1, child: pw.SizedBox()),
                      pw.Expanded(
                        flex: 2,
                        child: multiCard(qrs[2], qrSize: 150),
                      ),
                      pw.Expanded(flex: 1, child: pw.SizedBox()),
                    ],
                  ),
                ),
              ],
            );
          }

          return pw.Column(
            children: [
              topRow,
              pw.SizedBox(height: 8),
              pw.Expanded(
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Expanded(child: multiCard(qrs[2], qrSize: 150)),
                    pw.SizedBox(width: 8),
                    pw.Expanded(child: multiCard(qrs[3], qrSize: 150)),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    await Printing.layoutPdf(
      name: 'QR Plim - $companyName',
      onLayout: (_) async => Uint8List.fromList(await pdf.save()),
    );
  }
}
