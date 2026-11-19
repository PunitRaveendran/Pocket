import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/dates.dart';
import '../data/models.dart';
import '../state/ledger.dart';

class SummaryPdfExporter {
  const SummaryPdfExporter._();

  /// Formats paise into clean printable Rupees without requiring custom font assets.
  static String _formatRupees(int paise, {bool withSign = false}) {
    final sign = withSign && paise > 0 ? '+' : (paise < 0 ? '-' : '');
    final abs = paise.abs();
    final rupees = abs ~/ 100;
    final rem = abs % 100;

    // Simple thousands grouping
    final n = rupees.toString();
    final last3 = n.length > 3 ? n.substring(n.length - 3) : n;
    final rest = n.length > 3 ? n.substring(0, n.length - 3) : '';
    final grouped = rest.isNotEmpty ? '$rest,$last3' : last3;

    if (rem == 0) return '$sign Rs. $grouped';
    return '$sign Rs. $grouped.${rem.toString().padLeft(2, '0')}';
  }

  /// Builds a PDF Document containing the financial summary for the current cycle.
  static Future<pw.Document> buildPdf(Ledger ledger) async {
    final pdf = pw.Document();
    final today = LocalDate.today();
    final cycle = PayCycle.containing(today, ledger.settings.cycleStartDay);
    final s = ledger.settings;

    final stipend = s.stipendPaise;
    final fixedTotal = s.totalFixedDeductionsPaise;
    final effective = effectiveStipendForCycle(ledger, cycle);
    final ordinary = ordinaryThisCycle(ledger, cycle);
    final extra = extraThisCycle(ledger, cycle);
    final totalSpent = ordinary + extra;
    final balance = effective - totalSpent;

    final cycleRangeStr =
        '${DateFormat('d MMM yyyy').format(cycle.start.dateTime)} - ${DateFormat('d MMM yyyy').format(cycle.endInclusive.dateTime)}';
    final printedAtStr = DateFormat('d MMM yyyy, HH:mm').format(DateTime.now());

    // Analytics
    var chaiCanteenCount = 0;
    var largestSpend = 0;
    var largestMerchant = '';
    final catMap = <String, int>{};

    for (final t in ledger.transactions) {
      if (!cycle.contains(t.localDate)) continue;
      if (t.direction != Direction.debit) continue;

      final m = t.merchant.toLowerCase();
      if (m.contains('chai') || m.contains('tea') || m.contains('canteen') || m.contains('coffee') || m.contains('samosa')) {
        chaiCanteenCount++;
      }
      if (t.amountPaise > largestSpend) {
        largestSpend = t.amountPaise;
        largestMerchant = t.merchant;
      }
      catMap[t.categoryId] = (catMap[t.categoryId] ?? 0) + t.amountPaise;
    }

    final sortedCats = catMap.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final catRows = <List<String>>[];
    for (final e in sortedCats) {
      final name = ledger.categoryById(e.key)?.name ?? e.key;
      final pct = totalSpent > 0 ? ((e.value / totalSpent) * 100).toStringAsFixed(1) : '0';
      catRows.add([name, _formatRupees(e.value), '$pct %']);
    }

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'POCKET LEDGER',
                        style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                          letterSpacing: 2,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Monthly Cycle Financial Summary',
                        style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('Cycle: $cycleRangeStr', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
                      pw.Text('Generated: $printedAtStr', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 12),
              pw.Divider(thickness: 1.5, color: PdfColors.grey800),
              pw.SizedBox(height: 14),

              // Overview Section
              pw.Text('CYCLE OVERVIEW', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
              pw.SizedBox(height: 8),

              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
                children: [
                  _pdfTableRow('Monthly Base Stipend', _formatRupees(stipend)),
                  if (fixedTotal > 0)
                    _pdfTableRow('Fixed Deductions', '- ${_formatRupees(fixedTotal)}'),
                  _pdfTableRow('Effective Usable Allowance', _formatRupees(effective), isBold: true),
                  _pdfTableRow('Ordinary Daily Spends', _formatRupees(ordinary)),
                  _pdfTableRow('Outings & Trips (Extra)', _formatRupees(extra)),
                  _pdfTableRow('Total Money Spent', _formatRupees(totalSpent), isBold: true),
                  _pdfTableRow(
                    balance >= 0 ? 'Net Monthly Savings' : 'Net Overspent Deficit',
                    '${balance >= 0 ? "+" : "-"} ${_formatRupees(balance.abs())}',
                    isBold: true,
                    highlightColor: balance >= 0 ? PdfColors.green50 : PdfColors.red50,
                  ),
                ],
              ),

              pw.SizedBox(height: 20),

              // Category Breakdown Table
              pw.Text('CATEGORY BREAKDOWN', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
              pw.SizedBox(height: 8),

              if (catRows.isEmpty)
                pw.Text('No spending recorded for this cycle yet.', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600))
              else
                pw.TableHelper.fromTextArray(
                  headers: ['Category', 'Amount Spent', '% of Total'],
                  data: catRows,
                  headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
                  headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  cellHeight: 22,
                  cellAlignments: {
                    0: pw.Alignment.centerLeft,
                    1: pw.Alignment.centerRight,
                    2: pw.Alignment.centerRight,
                  },
                ),

              pw.SizedBox(height: 20),

              // Highlights
              pw.Text('CAMPUS HIGHLIGHTS & HABITS', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
              pw.SizedBox(height: 8),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                  color: PdfColors.grey100,
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('• Chai & Canteen Runs: $chaiCanteenCount times this cycle', style: const pw.TextStyle(fontSize: 10)),
                    if (largestSpend > 0)
                      pw.Text('• Largest Splurge: ${_formatRupees(largestSpend)} ($largestMerchant)', style: const pw.TextStyle(fontSize: 10)),
                    pw.Text('• Days in Cycle: ${cycle.lengthDays} days total', style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
              ),

              pw.Spacer(),

              // Footer
              pw.Divider(thickness: 0.5, color: PdfColors.grey400),
              pw.SizedBox(height: 4),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Pocket Ledger · Student Daily Budget & Allowance', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                  pw.Text('Confidential & Private to Device', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                ],
              ),
            ],
          );
        },
      ),
    );

    return pdf;
  }

  static pw.TableRow _pdfTableRow(
    String label,
    String value, {
    bool isBold = false,
    PdfColor? highlightColor,
  }) {
    return pw.TableRow(
      decoration: highlightColor != null ? pw.BoxDecoration(color: highlightColor) : null,
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: pw.Text(
            label,
            style: pw.TextStyle(fontSize: 10, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: pw.Text(
            value,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(fontSize: 10, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal),
          ),
        ),
      ],
    );
  }

  /// Generates the PDF and saves it to the Downloads or Documents directory.
  /// Returns the saved File.
  static Future<File> saveSummaryPdf(Ledger ledger) async {
    final pdf = await buildPdf(ledger);
    final today = LocalDate.today();
    final cycle = PayCycle.containing(today, ledger.settings.cycleStartDay);
    final filename = 'Pocket_Summary_${cycle.start.ymd}.pdf';

    final candidateDirs = <Directory>[];
    try {
      if (Platform.isAndroid) {
        candidateDirs.add(Directory('/storage/emulated/0/Download'));
      }
      final downloads = await getDownloadsDirectory();
      if (downloads != null) candidateDirs.add(downloads);
    } catch (_) {}

    try {
      final docs = await getApplicationDocumentsDirectory();
      candidateDirs.add(docs);
    } catch (_) {}

    final bytes = await pdf.save();

    for (final dir in candidateDirs) {
      try {
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final file = File('${dir.path}/$filename');
        await file.writeAsBytes(bytes);
        return file;
      } catch (_) {
        // Fall back to next directory if scoped storage prohibits writing
      }
    }

    final docs = await getApplicationDocumentsDirectory();
    final fallbackFile = File('${docs.path}/$filename');
    await fallbackFile.writeAsBytes(bytes);
    return fallbackFile;
  }
}

