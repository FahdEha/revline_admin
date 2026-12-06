import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models/models.dart';
import 'utils.dart';

/// Document generation.
///
/// Everything is produced in memory and handed to `downloadBytes`, so there is
/// no server round-trip and no plugin configuration on web.
abstract final class Export {
  static final _date = DateFormat('d MMM yyyy', 'en');

  // ---- invoice PDF --------------------------------------------------------
  static Future<Uint8List> invoicePdf(Invoice invoice) async {
    final doc = pw.Document();
    final gold = PdfColor.fromHex('#B98950');
    final ink = PdfColor.fromHex('#111418');
    final grey = PdfColor.fromHex('#6B7280');

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(44),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('REVLINE',
                        style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, letterSpacing: 3, color: ink)),
                    pw.SizedBox(height: 4),
                    pw.Text('Driven by Precision', style: pw.TextStyle(fontSize: 8, color: grey, letterSpacing: 2)),
                    pw.SizedBox(height: 14),
                    pw.Text('Smouha Flagship', style: pw.TextStyle(fontSize: 10, color: ink)),
                    pw.Text('14 Victor Emanuel Sq, Smouha, Alexandria', style: pw.TextStyle(fontSize: 8, color: grey)),
                    pw.Text('Tax ID 512-884-991', style: pw.TextStyle(fontSize: 8, color: grey)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('INVOICE', style: pw.TextStyle(fontSize: 16, letterSpacing: 4, color: gold)),
                    pw.SizedBox(height: 6),
                    pw.Text(invoice.number, style: pw.TextStyle(fontSize: 11, color: ink)),
                    pw.SizedBox(height: 10),
                    pw.Text('Issued  ${_date.format(invoice.issuedAt)}', style: pw.TextStyle(fontSize: 8, color: grey)),
                    pw.Text('Due     ${_date.format(invoice.dueAt)}', style: pw.TextStyle(fontSize: 8, color: grey)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 26),
            pw.Container(height: 1, color: PdfColor.fromHex('#E5E7EB')),
            pw.SizedBox(height: 18),
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('BILLED TO', style: pw.TextStyle(fontSize: 7, color: grey, letterSpacing: 1.5)),
                      pw.SizedBox(height: 5),
                      pw.Text(invoice.customerName, style: pw.TextStyle(fontSize: 11, color: ink)),
                      pw.Text('Vehicle ${invoice.plate}', style: pw.TextStyle(fontSize: 8, color: grey)),
                    ],
                  ),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('STATUS', style: pw.TextStyle(fontSize: 7, color: grey, letterSpacing: 1.5)),
                    pw.SizedBox(height: 5),
                    pw.Text(invoice.status.label.toUpperCase(),
                        style: pw.TextStyle(fontSize: 10, color: invoice.status == InvoiceStatus.paid ? PdfColor.fromHex('#0F7B5A') : gold)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 22),
            pw.Table(
              border: pw.TableBorder(
                horizontalInside: pw.BorderSide(color: PdfColor.fromHex('#EEF0F3'), width: 0.5),
              ),
              columnWidths: const {0: pw.FlexColumnWidth(6), 1: pw.FlexColumnWidth(1), 2: pw.FlexColumnWidth(2), 3: pw.FlexColumnWidth(2)},
              children: [
                pw.TableRow(
                  children: [
                    _th('Description', grey),
                    _th('Qty', grey, right: true),
                    _th('Unit', grey, right: true),
                    _th('Total', grey, right: true),
                  ],
                ),
                for (final l in invoice.lines)
                  pw.TableRow(
                    children: [
                      _td(l.description, ink),
                      _td('${l.qty}', grey, right: true),
                      _td(Fmt.egp(l.unitPrice, symbol: false), grey, right: true),
                      _td(Fmt.egp(l.total, symbol: false), ink, right: true),
                    ],
                  ),
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [
                pw.SizedBox(
                  width: 200,
                  child: pw.Column(
                    children: [
                      _totalRow('Subtotal', Fmt.egp(invoice.subtotal, symbol: false), grey, ink),
                      if (invoice.discount > 0) _totalRow('Discount', '-${Fmt.egp(invoice.discount, symbol: false)}', grey, ink),
                      _totalRow('VAT 14%', Fmt.egp(invoice.tax, symbol: false), grey, ink),
                      pw.SizedBox(height: 6),
                      pw.Container(height: 1, color: PdfColor.fromHex('#D9DDE3')),
                      pw.SizedBox(height: 6),
                      _totalRow('Total', 'EGP ${Fmt.egp(invoice.total, symbol: false)}', grey, ink, bold: true),
                    ],
                  ),
                ),
              ],
            ),
            pw.Spacer(),
            pw.Container(height: 1, color: PdfColor.fromHex('#E5E7EB')),
            pw.SizedBox(height: 10),
            pw.Text(
              'Thank you. Payment by card, InstaPay or Vodafone Cash. This invoice was generated by Revline.',
              style: pw.TextStyle(fontSize: 7, color: grey),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static pw.Widget _th(String text, PdfColor color, {bool right = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        child: pw.Text(text.toUpperCase(),
            textAlign: right ? pw.TextAlign.end : pw.TextAlign.start,
            style: pw.TextStyle(fontSize: 7, color: color, letterSpacing: 1)),
      );

  static pw.Widget _td(String text, PdfColor color, {bool right = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 7),
        child: pw.Text(text,
            textAlign: right ? pw.TextAlign.end : pw.TextAlign.start,
            style: pw.TextStyle(fontSize: 9, color: color)),
      );

  static pw.Widget _totalRow(String label, String value, PdfColor grey, PdfColor ink, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(fontSize: bold ? 10 : 8.5, color: grey)),
          pw.Text(value,
              style: pw.TextStyle(fontSize: bold ? 11 : 8.5, color: ink, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ],
      ),
    );
  }

  // ---- report PDF ---------------------------------------------------------
  static Future<Uint8List> reportPdf({
    required String title,
    required String subtitle,
    required List<(String, String)> summary,
    required List<String> columns,
    required List<List<String>> rows,
  }) async {
    final doc = pw.Document();
    final ink = PdfColor.fromHex('#111418');
    final grey = PdfColor.fromHex('#6B7280');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(44),
        build: (context) => [
          pw.Text('REVLINE', style: pw.TextStyle(fontSize: 12, letterSpacing: 3, color: grey)),
          pw.SizedBox(height: 10),
          pw.Text(title, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: ink)),
          pw.SizedBox(height: 4),
          pw.Text(subtitle, style: pw.TextStyle(fontSize: 9, color: grey)),
          pw.SizedBox(height: 20),
          pw.Wrap(
            spacing: 26,
            runSpacing: 12,
            children: [
              for (final s in summary)
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(s.$2, style: pw.TextStyle(fontSize: 14, color: ink, fontWeight: pw.FontWeight.bold)),
                    pw.Text(s.$1.toUpperCase(), style: pw.TextStyle(fontSize: 6.5, color: grey, letterSpacing: 1.2)),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            headers: columns,
            data: rows,
            headerStyle: pw.TextStyle(fontSize: 7.5, color: grey, letterSpacing: 1),
            cellStyle: pw.TextStyle(fontSize: 8.5, color: ink),
            headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#F5F6F8')),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            border: null,
          ),
        ],
      ),
    );
    return doc.save();
  }

  // ---- Excel --------------------------------------------------------------
  static Uint8List sheet({
    required String name,
    required List<String> headers,
    required List<List<dynamic>> rows,
    List<(String, num)> summary = const [],
  }) {
    final book = Excel.createExcel();
    final sheet = book[name];
    book.setDefaultSheet(name);
    book.delete('Sheet1');

    var r = 0;
    final titleStyle = CellStyle(bold: true, fontSize: 16, fontColorHex: ExcelColor.fromHexString('#111418'));
    final headerStyle = CellStyle(bold: true, fontSize: 10, backgroundColorHex: ExcelColor.fromHexString('#EFE3D0'));
    final moneyStyle = CellStyle(numberFormat: NumFormat.custom(formatCode: '#,##0'), fontSize: 10);

    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r)).value = TextCellValue(name);
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r)).cellStyle = titleStyle;
    r += 2;

    for (final s in summary) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r)).value = TextCellValue(s.$1);
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r)).value = DoubleCellValue(s.$2.toDouble());
      r++;
    }
    if (summary.isNotEmpty) r++;

    for (var c = 0; c < headers.length; c++) {
      final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
      cell.value = TextCellValue(headers[c]);
      cell.cellStyle = headerStyle;
    }
    r++;

    for (final row in rows) {
      for (var c = 0; c < row.length; c++) {
        final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
        final v = row[c];
        if (v is num) {
          cell.value = DoubleCellValue(v.toDouble());
          cell.cellStyle = moneyStyle;
        } else {
          cell.value = TextCellValue('$v');
        }
      }
      r++;
    }

    return Uint8List.fromList(book.encode()!);
  }
}
