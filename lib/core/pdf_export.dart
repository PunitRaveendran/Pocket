import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/dates.dart';
import '../data/models.dart';
import '../domain/trip_splitter.dart';
import '../state/ledger.dart';
import 'export_file_saver.dart';

export 'export_file_saver.dart' show ExportFileResult;

typedef PdfExportResult = ExportFileResult;

class SummaryPdfExporter {
  const SummaryPdfExporter._();

  /// Formats paise into clean printable Rupees (e.g. Rs. 1,234.50 or Rs. 500)
  /// using standard PDF typography without requiring embedded font assets.
  static String _formatRupees(int paise, {bool withSign = false}) {
    final sign = withSign ? (paise > 0 ? '+' : (paise < 0 ? '-' : '')) : (paise < 0 ? '-' : '');
    final abs = paise.abs();
    final rupees = abs ~/ 100;
    final rem = abs % 100;

    final n = rupees.toString();
    final last3 = n.length > 3 ? n.substring(n.length - 3) : n;
    final rest = n.length > 3 ? n.substring(0, n.length - 3) : '';
    final grouped = rest.isNotEmpty ? '$rest,$last3' : last3;

    if (rem == 0) return '$sign Rs. $grouped';
    return '$sign Rs. $grouped.${rem.toString().padLeft(2, '0')}';
  }

  /// Sanitizes text to Latin-1/ASCII safe characters so PDF Helvetica font
  /// renders cleanly without throwing or printing missing-glyph warnings.
  static String _cleanPdfText(String text) {
    final s = text
        .replaceAll('·', '-')
        .replaceAll('•', '-')
        .replaceAll('₹', 'Rs.')
        .replaceAll('–', '-')
        .replaceAll('—', '-');
    final buffer = StringBuffer();
    for (final rune in s.runes) {
      if (rune <= 255) {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString().trim();
  }

  /// Builds a multi-page PDF document containing the executive financial summary,
  /// category breakdown, and the complete itemized transaction ledger for [targetCycle].
  static Future<pw.Document> buildPdf(Ledger ledger, {PayCycle? targetCycle}) async {
    final pdf = pw.Document();
    final today = LocalDate.today();
    final cycle = targetCycle ?? PayCycle.containing(today, ledger.settings.cycleStartDay);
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

    // Filter and chronologically sort all transactions for the cycle
    final cycleTxns = ledger.transactions.where((t) => cycle.contains(t.localDate)).toList()
      ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

    var chaiCanteenCount = 0;
    var largestSpend = 0;
    var largestMerchant = '';
    var debitCount = 0;
    var creditCount = 0;
    var totalCreditPaise = 0;
    final catMap = <String, int>{};

    for (final t in cycleTxns) {
      if (t.direction == Direction.debit) {
        debitCount++;
        catMap[t.categoryId] = (catMap[t.categoryId] ?? 0) + t.amountPaise;

        if (t.amountPaise > largestSpend) {
          largestSpend = t.amountPaise;
          final catName = ledger.categoryById(t.categoryId)?.name ?? 'Expense';
          largestMerchant = _cleanPdfText(t.merchant.trim().isNotEmpty ? t.merchant.trim() : catName);
        }

        final combined = '${t.merchant} ${t.note}'.toLowerCase();
        if (combined.contains('chai') ||
            combined.contains('tea') ||
            combined.contains('canteen') ||
            combined.contains('coffee') ||
            combined.contains('samosa') ||
            combined.contains('maggi')) {
          chaiCanteenCount++;
        }
      } else {
        creditCount++;
        totalCreditPaise += t.amountPaise;
      }
    }

    final catRows = _buildCategoryRows(ledger, catMap, totalSpent);
    final itemizedTable = _buildItemizedTable(
      ledger,
      cycleTxns,
      includeBucketColumn: true,
      debitCount: debitCount,
      creditCount: creditCount,
      netTotalPaise: totalSpent,
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        header: (pw.Context context) => _buildHeader(
          context,
          subtitle: 'Monthly Cycle Financial Statement & Itemized Spends',
          rightLine1: 'Cycle: $cycleRangeStr',
          rightLine2: 'Generated: $printedAtStr',
          rightLine3: '${cycleTxns.length} transactions recorded',
          continuationTitle: 'Pocket Ledger - Itemized Statement ($cycleRangeStr)',
        ),
        footer: _buildFooter,
        build: (pw.Context context) => [
          // Executive Overview
          pw.Text('EXECUTIVE SUMMARY',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8)),
          pw.SizedBox(height: 6),

          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Left Box: Budget & Balance
              pw.Expanded(
                child: pw.Container(
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                  ),
                  child: pw.Table(
                    border: pw.TableBorder.all(color: PdfColors.grey200, width: 0.5),
                    children: [
                      _summaryTableRow('Base Stipend', _formatRupees(stipend)),
                      if (fixedTotal > 0) _summaryTableRow('Fixed Deductions', '- ${_formatRupees(fixedTotal)}'),
                      _summaryTableRow('Usable Allowance', _formatRupees(effective), isBold: true),
                      _summaryTableRow('Total Spent', _formatRupees(totalSpent), isBold: true),
                      _summaryTableRow(
                        balance >= 0 ? 'Net Monthly Savings' : 'Net Overspend Deficit',
                        '${balance >= 0 ? "+" : "-"} ${_formatRupees(balance.abs())}',
                        isBold: true,
                        highlightColor: balance >= 0 ? PdfColors.green50 : PdfColors.red50,
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 12),
              // Right Box: Habits & Breakdown
              pw.Expanded(
                child: pw.Container(
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                  ),
                  child: pw.Table(
                    border: pw.TableBorder.all(color: PdfColors.grey200, width: 0.5),
                    children: [
                      _summaryTableRow('Daily Allowance Spends', _formatRupees(ordinary)),
                      _summaryTableRow('Outings & Trips (Extra)', _formatRupees(extra)),
                      if (totalCreditPaise > 0)
                        _summaryTableRow('Refunds / Inflow', '+ ${_formatRupees(totalCreditPaise)}'),
                      _summaryTableRow('Chai & Canteen Visits', '$chaiCanteenCount runs'),
                      if (largestSpend > 0)
                        _summaryTableRow('Largest Splurge', '${_formatRupees(largestSpend)} ($largestMerchant)'),
                      _summaryTableRow('Cycle Duration', '${cycle.lengthDays} days total'),
                    ],
                  ),
                ),
              ),
            ],
          ),

          pw.SizedBox(height: 14),

          // Category Breakdown
          pw.Text('CATEGORY BREAKDOWN',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8)),
          pw.SizedBox(height: 6),

          if (catRows.isEmpty)
            pw.Text('No category spending recorded for this cycle.',
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600))
          else
            pw.TableHelper.fromTextArray(
              headers: ['Category', 'Amount Spent', '% of Total'],
              data: catRows,
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
              cellHeight: 18,
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerRight,
                2: pw.Alignment.centerRight,
              },
            ),

          pw.SizedBox(height: 16),

          // Itemized Transaction Section Header
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'ITEMIZED TRANSACTION HISTORY & REASONS',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8),
                  ),
                  pw.SizedBox(height: 1),
                  pw.Text(
                    'Complete itemized list of all reasons, merchants, and notes for money spent this cycle.',
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
                  ),
                ],
              ),
              pw.Text(
                '${cycleTxns.length} records',
                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700),
              ),
            ],
          ),
          pw.SizedBox(height: 6),

          if (itemizedTable != null)
            itemizedTable
          else
            pw.Container(
              padding: const pw.EdgeInsets.all(16),
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                color: PdfColors.grey50,
              ),
              child: pw.Text(
                'No transactions recorded for this billing cycle yet.',
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
              ),
            ),
        ],
      ),
    );

    return pdf;
  }

  /// Builds a dedicated multi-page PDF statement for a single [outing] session
  /// and its associated [txns].
  static Future<pw.Document> buildOutingPdf(
    Ledger ledger, {
    required Outing outing,
    required List<Txn> txns,
  }) async {
    final pdf = pw.Document();
    final safeTitle = _cleanPdfText(outing.title.isNotEmpty ? outing.title : 'Outing');
    final outingDateStr = DateFormat('d MMM yyyy').format(outing.localDate.dateTime);
    final printedAtStr = DateFormat('d MMM yyyy, HH:mm').format(DateTime.now());

    final sortedTxns = List<Txn>.from(txns)
      ..sort((a, b) => a.occurredAtMs.compareTo(b.occurredAtMs));

    var debitCount = 0;
    var creditCount = 0;
    var totalDebitPaise = 0;
    var totalCreditPaise = 0;
    var largestSpend = 0;
    var largestItem = '';
    final catMap = <String, int>{};

    for (final t in sortedTxns) {
      if (t.direction == Direction.debit) {
        debitCount++;
        totalDebitPaise += t.amountPaise;
        catMap[t.categoryId] = (catMap[t.categoryId] ?? 0) + t.amountPaise;
        if (t.amountPaise > largestSpend) {
          largestSpend = t.amountPaise;
          final label = t.note.trim().isNotEmpty
              ? t.note.trim()
              : (t.merchant.trim().isNotEmpty ? t.merchant.trim() : 'Spend');
          largestItem = _cleanPdfText(label);
        }
      } else {
        creditCount++;
        totalCreditPaise += t.amountPaise;
      }
    }

    final netTotal = totalDebitPaise - totalCreditPaise;
    final avgSpend = debitCount > 0 ? totalDebitPaise ~/ debitCount : 0;

    String dateSpanStr = outingDateStr;
    if (sortedTxns.isNotEmpty) {
      final firstDate = DateFormat('d MMM').format(sortedTxns.first.occurredAt);
      final lastDate = DateFormat('d MMM yyyy').format(sortedTxns.last.occurredAt);
      if (sortedTxns.first.localDate != sortedTxns.last.localDate) {
        dateSpanStr = '$firstDate - $lastDate';
      }
    }

    final catRows = _buildCategoryRows(ledger, catMap, totalDebitPaise);
    final itemizedTable = _buildItemizedTable(
      ledger,
      sortedTxns,
      includeBucketColumn: false,
      debitCount: debitCount,
      creditCount: creditCount,
      netTotalPaise: netTotal,
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        header: (pw.Context context) => _buildHeader(
          context,
          subtitle: 'Outing & Trip Expense Statement - $safeTitle',
          rightLine1: 'Date: $dateSpanStr',
          rightLine2: 'Generated: $printedAtStr',
          rightLine3: '${sortedTxns.length} ${sortedTxns.length == 1 ? 'item' : 'items'} logged',
          continuationTitle: 'Pocket Ledger - $safeTitle ($dateSpanStr)',
        ),
        footer: _buildFooter,
        build: (pw.Context context) => [
          pw.Text('OUTING SUMMARY',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8)),
          pw.SizedBox(height: 6),

          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Container(
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                  ),
                  child: pw.Table(
                    border: pw.TableBorder.all(color: PdfColors.grey200, width: 0.5),
                    children: [
                      _summaryTableRow('Session / Trip', safeTitle, isBold: true),
                      _summaryTableRow('Period', dateSpanStr),
                      _summaryTableRow('Total Expenses', _formatRupees(totalDebitPaise)),
                      if (totalCreditPaise > 0)
                        _summaryTableRow('Refunds / Reimbursements', '+ ${_formatRupees(totalCreditPaise)}'),
                      _summaryTableRow(
                        'Net Outing Spend',
                        _formatRupees(netTotal),
                        isBold: true,
                        highlightColor: PdfColor.fromHex('#F3E8FF'),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Container(
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                  ),
                  child: pw.Table(
                    border: pw.TableBorder.all(color: PdfColors.grey200, width: 0.5),
                    children: [
                      _summaryTableRow('Expense Entries', '$debitCount items'),
                      if (creditCount > 0) _summaryTableRow('Refund Entries', '$creditCount items'),
                      if (avgSpend > 0) _summaryTableRow('Average Per Expense', _formatRupees(avgSpend)),
                      if (largestSpend > 0)
                        _summaryTableRow('Largest Expense', '${_formatRupees(largestSpend)} ($largestItem)'),
                      if (outing.note.trim().isNotEmpty)
                        _summaryTableRow('Trip Note', _cleanPdfText(outing.note)),
                    ],
                  ),
                ),
              ),
            ],
          ),

          if (catRows.length > 1) ...[
            pw.SizedBox(height: 14),
            pw.Text('CATEGORY BREAKDOWN',
                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: ['Category', 'Amount Spent', '% of Outing'],
              data: catRows,
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
              cellHeight: 18,
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerRight,
                2: pw.Alignment.centerRight,
              },
            ),
          ],

          pw.SizedBox(height: 16),

          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'ITEMIZED OUTING EXPENSES',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8),
                  ),
                  pw.SizedBox(height: 1),
                  pw.Text(
                    'Every item, reason, and note logged under "$safeTitle".',
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
                  ),
                ],
              ),
              pw.Text(
                '${sortedTxns.length} records',
                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700),
              ),
            ],
          ),
          pw.SizedBox(height: 6),

          if (itemizedTable != null)
            itemizedTable
          else
            pw.Container(
              padding: const pw.EdgeInsets.all(16),
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                color: PdfColors.grey50,
              ),
              child: pw.Text(
                'No expenses recorded for this outing yet.',
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
              ),
            ),
        ],
      ),
    );

    return pdf;
  }

  static List<List<String>> _buildCategoryRows(
    Ledger ledger,
    Map<String, int> catMap,
    int totalPaise,
  ) {
    final sortedCats = catMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final catRows = <List<String>>[];
    for (final e in sortedCats) {
      final name = _cleanPdfText(ledger.categoryById(e.key)?.name ?? e.key);
      final pct = totalPaise > 0 ? ((e.value / totalPaise) * 100).toStringAsFixed(1) : '0';
      catRows.add([name, _formatRupees(e.value), '$pct%']);
    }
    return catRows;
  }

  static pw.Widget? _buildItemizedTable(
    Ledger ledger,
    List<Txn> txns, {
    required bool includeBucketColumn,
    required int debitCount,
    required int creditCount,
    required int netTotalPaise,
  }) {
    if (txns.isEmpty) return null;

    final itemizedRows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
          color: PdfColors.grey200,
          border: pw.Border(
            top: pw.BorderSide(color: PdfColors.grey400, width: 0.5),
            bottom: pw.BorderSide(color: PdfColors.grey400, width: 1.0),
          ),
        ),
        children: [
          _cell('#', isHeader: true, align: pw.TextAlign.center),
          _cell('Date & Time', isHeader: true),
          _cell('Reason / Merchant & Note', isHeader: true),
          _cell('Category', isHeader: true),
          if (includeBucketColumn) _cell('Bucket', isHeader: true, align: pw.TextAlign.center),
          _cell('Amount', isHeader: true, align: pw.TextAlign.right),
        ],
      ),
    ];

    for (var i = 0; i < txns.length; i++) {
      final t = txns[i];
      final isEven = (i % 2) == 0;
      final rowBg = isEven ? PdfColors.white : PdfColor.fromHex('#F8F9FA');

      final cat = ledger.categoryById(t.categoryId);
      final catName = _cleanPdfText(cat?.name ?? 'General');
      final title = _cleanPdfText(t.displayTitle(catName));

      String? subtitle;
      final recipient = t.displayRecipient;
      if (recipient != null && recipient.toLowerCase() != title.toLowerCase()) {
        subtitle = recipient;
        if (t.note.trim().isNotEmpty && t.note.trim() != recipient) {
          subtitle = '$recipient - ${t.note.trim()}';
        }
      } else if (t.note.trim().isNotEmpty && t.note.trim().toLowerCase() != title.toLowerCase()) {
        subtitle = t.note.trim();
      }
      if (subtitle != null) {
        subtitle = _cleanPdfText(subtitle);
        if (subtitle.isEmpty) subtitle = null;
      }

      final isOuting = t.bucket == Bucket.outing;
      String bucketLabel = 'Daily';
      if (isOuting) {
        Outing? outing;
        for (final o in ledger.outings) {
          if (o.id == t.outingId) {
            outing = o;
            break;
          }
        }
        bucketLabel = outing != null ? 'Outing: ${_cleanPdfText(outing.title)}' : 'Outing';
      }

      final isCredit = t.direction == Direction.credit;
      final dateStr = DateFormat('dd MMM').format(t.occurredAt);
      final timeStr = DateFormat('hh:mm a').format(t.occurredAt);
      final amountStr = isCredit ? '+ ${_formatRupees(t.amountPaise)}' : _formatRupees(t.amountPaise);

      itemizedRows.add(
        pw.TableRow(
          decoration: pw.BoxDecoration(
            color: rowBg,
            border: const pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
            ),
          ),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: pw.Text(
                '${i + 1}',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                textAlign: pw.TextAlign.center,
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    dateStr,
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.grey900),
                  ),
                  pw.Text(
                    timeStr,
                    style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
                  ),
                ],
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    title,
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.grey900),
                  ),
                  if (subtitle != null) ...[
                    pw.SizedBox(height: 1),
                    pw.Text(
                      subtitle,
                      style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
                    ),
                  ],
                ],
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: pw.Text(
                catName,
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey800),
              ),
            ),
            if (includeBucketColumn)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                child: pw.Container(
                  alignment: pw.Alignment.center,
                  padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
                  decoration: pw.BoxDecoration(
                    color: isOuting ? PdfColor.fromHex('#F3E8FF') : PdfColor.fromHex('#F3F4F6'),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
                  ),
                  child: pw.Text(
                    bucketLabel,
                    style: pw.TextStyle(
                      fontSize: 7,
                      fontWeight: pw.FontWeight.bold,
                      color: isOuting ? PdfColor.fromHex('#6B21A8') : PdfColor.fromHex('#374151'),
                    ),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
              ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: pw.Text(
                amountStr,
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: isCredit ? PdfColors.green800 : PdfColors.grey900,
                ),
                textAlign: pw.TextAlign.right,
              ),
            ),
          ],
        ),
      );
    }

    itemizedRows.add(
      pw.TableRow(
        decoration: const pw.BoxDecoration(
          color: PdfColors.grey200,
          border: pw.Border(
            top: pw.BorderSide(color: PdfColors.grey500, width: 1.0),
          ),
        ),
        children: [
          _cell('', align: pw.TextAlign.center),
          _cell('TOTALS', isHeader: true),
          _cell(
            '${txns.length} spends ($debitCount expenses, $creditCount refunds)',
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey800),
          ),
          if (includeBucketColumn) ...[
            _cell(''),
            _cell('Net Spent', isHeader: true, align: pw.TextAlign.center),
          ] else
            _cell('Net Spent', isHeader: true, align: pw.TextAlign.right),
          _cell(
            _formatRupees(netTotalPaise),
            isHeader: true,
            align: pw.TextAlign.right,
          ),
        ],
      ),
    );

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
      columnWidths: includeBucketColumn
          ? const {
              0: pw.FixedColumnWidth(24),
              1: pw.FixedColumnWidth(75),
              2: pw.FlexColumnWidth(3.0),
              3: pw.FlexColumnWidth(1.4),
              4: pw.FixedColumnWidth(55),
              5: pw.FixedColumnWidth(80),
            }
          : const {
              0: pw.FixedColumnWidth(24),
              1: pw.FixedColumnWidth(78),
              2: pw.FlexColumnWidth(3.2),
              3: pw.FlexColumnWidth(1.5),
              4: pw.FixedColumnWidth(84),
            },
      children: itemizedRows,
    );
  }

  static pw.Widget _buildHeader(
    pw.Context context, {
    required String subtitle,
    required String rightLine1,
    required String rightLine2,
    required String rightLine3,
    required String continuationTitle,
  }) {
    if (context.pageNumber == 1) {
      return pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 12),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'POCKET LEDGER',
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          letterSpacing: 2,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        subtitle,
                        style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(rightLine1,
                        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.grey900)),
                    pw.Text(rightLine2,
                        style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600)),
                    pw.Text(rightLine3,
                        style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 1.2, color: PdfColors.grey800),
          ],
        ),
      );
    }

    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 10),
      padding: const pw.EdgeInsets.only(bottom: 5),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            continuationTitle,
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildFooter(pw.Context context) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 10),
      padding: const pw.EdgeInsets.only(top: 5),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Pocket Ledger - Student Daily Budget & Expense Tracker - Confidential & Local to Device',
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
          ),
        ],
      ),
    );
  }

  static pw.Widget _cell(
    String text, {
    bool isHeader = false,
    pw.TextAlign align = pw.TextAlign.left,
    pw.TextStyle? style,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: pw.Text(
        text,
        textAlign: align,
        style: style ??
            pw.TextStyle(
              fontSize: isHeader ? 8.5 : 8,
              fontWeight: isHeader ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: isHeader ? PdfColors.grey900 : PdfColors.grey800,
            ),
      ),
    );
  }

  static pw.TableRow _summaryTableRow(
    String label,
    String value, {
    bool isBold = false,
    PdfColor? highlightColor,
  }) {
    return pw.TableRow(
      decoration: highlightColor != null ? pw.BoxDecoration(color: highlightColor) : null,
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
          child: pw.Text(
            label,
            style: pw.TextStyle(fontSize: 8.5, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
          child: pw.Text(
            value,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(fontSize: 8.5, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal),
          ),
        ),
      ],
    );
  }

  /// Generates the cycle summary PDF and saves it to Downloads.
  static Future<ExportFileResult> saveSummaryPdf(Ledger ledger, {PayCycle? targetCycle}) async {
    final pdf = await buildPdf(ledger, targetCycle: targetCycle);
    final today = LocalDate.today();
    final cycle = targetCycle ?? PayCycle.containing(today, ledger.settings.cycleStartDay);
    final filename = 'Pocket_Statement_${cycle.start.ymd}.pdf';
    final bytes = await pdf.save();

    return ExportFileSaver.saveBytes(
      bytes: bytes,
      filename: filename,
      mimeType: 'application/pdf',
    );
  }

  /// Generates a dedicated PDF statement for a single [outing] session and saves it to Downloads.
  static Future<ExportFileResult> saveOutingPdf(
    Ledger ledger, {
    required Outing outing,
    required List<Txn> txns,
  }) async {
    final pdf = await buildOutingPdf(ledger, outing: outing, txns: txns);
    final token = ExportFileSaver.safeFileToken(outing.title, fallback: 'Outing');
    final filename = 'Pocket_Outing_${token}_${outing.localDate.ymd}.pdf';
    final bytes = await pdf.save();

    return ExportFileSaver.saveBytes(
      bytes: bytes,
      filename: filename,
      mimeType: 'application/pdf',
    );
  }

  /// Builds a clean Khatabook / Passbook-style running-balance PDF statement for a single friend,
  /// showing Total Credit(+), Total Debit(-), Net Balance, and running balance per entry.
  static Future<pw.Document> buildFriendLedgerPdf(
    FriendPassbook passbook, {
    bool includeSettled = false,
  }) async {
    final pdf = pw.Document();
    final safeName = _cleanPdfText(passbook.friendName.isNotEmpty ? passbook.friendName : 'Friend');
    final dateStr = DateFormat('dd / MM / yyyy').format(passbook.asOfDate.dateTime);
    final printedAtStr = DateFormat('d MMM yyyy, HH:mm').format(DateTime.now());

    final red = PdfColor.fromHex('#DC2626');
    final green = PdfColor.fromHex('#15803D');

    final net = passbook.netBalancePaise;
    final statusMsg = net < 0
        ? 'You need to give an amount of ${_formatRupees(net.abs())}.'
        : net > 0
            ? 'You will get back an amount of ${_formatRupees(net)}.'
            : 'All settled up with $safeName.';
    final statusColor = net < 0 ? red : (net > 0 ? green : PdfColors.grey800);

    final rows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
          color: PdfColors.grey100,
          border: pw.Border(
            top: pw.BorderSide(color: PdfColors.grey500, width: 0.8),
            bottom: pw.BorderSide(color: PdfColors.grey700, width: 1.0),
          ),
        ),
        children: [
          _cell('Date', isHeader: true),
          _cell('Notes', isHeader: true),
          _cell('Debit (-)', isHeader: true, align: pw.TextAlign.right),
          _cell('Credit (+)', isHeader: true, align: pw.TextAlign.right),
          _cell('Bal', isHeader: true, align: pw.TextAlign.right),
        ],
      ),
    ];

    for (var i = 0; i < passbook.entries.length; i++) {
      final entry = passbook.entries[i];
      final s = entry.split;
      final rowBg = (i % 2 == 0) ? PdfColors.white : PdfColor.fromHex('#FAFAFA');
      final dStr = DateFormat('dd MMM yy').format(s.localDate.dateTime);
      final tStr = DateFormat('hh:mm a').format(s.occurredAt);
      final noteText = _cleanPdfText(s.note.isNotEmpty ? s.note : 'Split');
      final settledTag = (includeSettled && s.isSettled) ? ' [Settled]' : '';
      final debitStr = entry.debitPaise > 0 ? _formatRupees(entry.debitPaise) : '';
      final creditStr = entry.creditPaise > 0 ? _formatRupees(entry.creditPaise) : '';
      final balStr = _formatRupees(entry.runningBalancePaise, withSign: true);

      rows.add(
        pw.TableRow(
          decoration: pw.BoxDecoration(
            color: rowBg,
            border: const pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
            ),
          ),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(dStr, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.grey900)),
                  pw.Text(tStr, style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600)),
                ],
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
              child: pw.Text(
                '$noteText$settledTag',
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey900),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
              child: pw.Text(
                debitStr,
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(fontSize: 8.5, color: red, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
              child: pw.Text(
                creditStr,
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(fontSize: 8.5, color: green, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
              child: pw.Text(
                balStr,
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: entry.runningBalancePaise < 0
                      ? red
                      : (entry.runningBalancePaise > 0 ? green : PdfColors.grey800),
                ),
              ),
            ),
          ],
        ),
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        header: (pw.Context context) {
          if (context.pageNumber == 1) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('POCKET LEDGER - FRIEND STATEMENT',
                            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600, letterSpacing: 1)),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          safeName,
                          style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColors.grey900),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text('Date: $dateStr',
                            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.grey900)),
                        pw.Text('Generated: $printedAtStr',
                            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  statusMsg,
                  style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: statusColor),
                ),
                pw.SizedBox(height: 10),
                // 3-Column Summary Box matching passbook layout
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey500, width: 0.8),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Total Credit (+)', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                          pw.SizedBox(height: 3),
                          pw.Text(
                            _formatRupees(passbook.totalCreditPaise),
                            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: green),
                          ),
                        ],
                      ),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        children: [
                          pw.Text('Total Debit (-)', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                          pw.SizedBox(height: 3),
                          pw.Text(
                            _formatRupees(passbook.totalDebitPaise),
                            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: red),
                          ),
                        ],
                      ),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text('Net Balance', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                          pw.SizedBox(height: 3),
                          pw.Text(
                            _formatRupees(net, withSign: true),
                            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: statusColor),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 14),
              ],
            );
          }

          return pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 10),
            padding: const pw.EdgeInsets.only(bottom: 5),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Pocket Ledger - $safeName ($dateStr)',
                    style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
                    style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
              ],
            ),
          );
        },
        footer: _buildFooter,
        build: (pw.Context context) => [
          if (passbook.entries.isEmpty)
            pw.Text('No entries recorded for $safeName.',
                style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey600))
          else
            pw.Table(
              columnWidths: const {
                0: pw.FixedColumnWidth(72),
                1: pw.FlexColumnWidth(2.6),
                2: pw.FixedColumnWidth(72),
                3: pw.FixedColumnWidth(72),
                4: pw.FixedColumnWidth(78),
              },
              children: rows,
            ),
        ],
      ),
    );

    return pdf;
  }

  static Future<ExportFileResult> saveFriendLedgerPdf(
    FriendPassbook passbook, {
    bool includeSettled = false,
  }) async {
    final pdf = await buildFriendLedgerPdf(passbook, includeSettled: includeSettled);
    final token = ExportFileSaver.safeFileToken(passbook.friendName, fallback: 'Friend');
    final filename = 'Pocket_Statement_${token}_${passbook.asOfDate.ymd}.pdf';
    final bytes = await pdf.save();
    return ExportFileSaver.saveBytes(
      bytes: bytes,
      filename: filename,
      mimeType: 'application/pdf',
    );
  }

  /// Builds a PDF for a Trip / Group "Who Owes Whom" settlement session.
  static Future<pw.Document> buildTripSettlementPdf({
    required String tripName,
    required List<TripExpense> expenses,
    required TripSettlementSummary summary,
  }) async {
    final pdf = pw.Document();
    final safeTrip = _cleanPdfText(tripName.isNotEmpty ? tripName : 'Group Trip');
    final printedAtStr = DateFormat('d MMM yyyy, HH:mm').format(DateTime.now());
    final red = PdfColor.fromHex('#DC2626');
    final green = PdfColor.fromHex('#15803D');

    final transferRows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          _cell('Who Pays', isHeader: true),
          _cell('Pays Whom', isHeader: true),
          _cell('Amount', isHeader: true, align: pw.TextAlign.right),
        ],
      ),
    ];

    for (final tr in summary.transfers) {
      transferRows.add(
        pw.TableRow(
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
          ),
          children: [
            _cell(_cleanPdfText(tr.from), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: red)),
            _cell(_cleanPdfText(tr.to), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: green)),
            _cell(_formatRupees(tr.amountPaise),
                align: pw.TextAlign.right, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          ],
        ),
      );
    }

    final balanceRows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          _cell('Person', isHeader: true),
          _cell('Total Paid', isHeader: true, align: pw.TextAlign.right),
          _cell('Fair Share', isHeader: true, align: pw.TextAlign.right),
          _cell('Net (+Get / -Give)', isHeader: true, align: pw.TextAlign.right),
        ],
      ),
    ];

    for (final b in summary.balances) {
      final netColor = b.netPaise > 0 ? green : (b.netPaise < 0 ? red : PdfColors.grey800);
      balanceRows.add(
        pw.TableRow(
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
          ),
          children: [
            _cell(_cleanPdfText(b.name), style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
            _cell(_formatRupees(b.totalPaidPaise), align: pw.TextAlign.right),
            _cell(_formatRupees(b.fairSharePaise), align: pw.TextAlign.right),
            _cell(
              _formatRupees(b.netPaise, withSign: true),
              align: pw.TextAlign.right,
              style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: netColor),
            ),
          ],
        ),
      );
    }

    final expenseRows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          _cell('#', isHeader: true, align: pw.TextAlign.center),
          _cell('Expense / Item', isHeader: true),
          _cell('Paid By', isHeader: true),
          _cell('Split Among', isHeader: true),
          _cell('Amount', isHeader: true, align: pw.TextAlign.right),
        ],
      ),
    ];

    for (var i = 0; i < expenses.length; i++) {
      final e = expenses[i];
      expenseRows.add(
        pw.TableRow(
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
          ),
          children: [
            _cell('${i + 1}', align: pw.TextAlign.center),
            _cell(_cleanPdfText(e.title.isNotEmpty ? e.title : 'Expense')),
            _cell(_cleanPdfText(e.paidBy)),
            _cell(_cleanPdfText(e.splitAmong.join(', '))),
            _cell(_formatRupees(e.amountPaise), align: pw.TextAlign.right, isHeader: true),
          ],
        ),
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        header: (pw.Context context) => _buildHeader(
          context,
          subtitle: 'Trip Group Split & Who-Owes-Whom Statement - $safeTrip',
          rightLine1: 'Total Spend: ${_formatRupees(summary.totalExpensePaise)}',
          rightLine2: 'Generated: $printedAtStr',
          rightLine3: '${summary.balances.length} people - ${expenses.length} expenses',
          continuationTitle: 'Pocket Ledger - Trip Split ($safeTrip)',
        ),
        footer: _buildFooter,
        build: (pw.Context context) => [
          pw.Text('WHO OWES WHOM (SETTLEMENT PLAN)',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8)),
          pw.SizedBox(height: 6),
          if (summary.transfers.isEmpty)
            pw.Text('Everyone is already even - no transfers needed.',
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700))
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: const {
                0: pw.FlexColumnWidth(1.5),
                1: pw.FlexColumnWidth(1.5),
                2: pw.FixedColumnWidth(90),
              },
              children: transferRows,
            ),
          pw.SizedBox(height: 16),

          pw.Text('PER-PERSON BREAKDOWN',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8)),
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.6),
              1: pw.FixedColumnWidth(85),
              2: pw.FixedColumnWidth(85),
              3: pw.FixedColumnWidth(100),
            },
            children: balanceRows,
          ),
          pw.SizedBox(height: 16),

          pw.Text('ITEMIZED GROUP EXPENSES (${expenses.length})',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 0.8)),
          pw.SizedBox(height: 6),
          if (expenses.isEmpty)
            pw.Text('No group expenses logged.', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600))
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: const {
                0: pw.FixedColumnWidth(24),
                1: pw.FlexColumnWidth(2.0),
                2: pw.FlexColumnWidth(1.2),
                3: pw.FlexColumnWidth(2.0),
                4: pw.FixedColumnWidth(80),
              },
              children: expenseRows,
            ),
        ],
      ),
    );

    return pdf;
  }

  static Future<ExportFileResult> saveTripSettlementPdf({
    required String tripName,
    required List<TripExpense> expenses,
    required TripSettlementSummary summary,
  }) async {
    final pdf = await buildTripSettlementPdf(tripName: tripName, expenses: expenses, summary: summary);
    final token = ExportFileSaver.safeFileToken(tripName, fallback: 'Trip');
    final filename = 'Pocket_Trip_Split_${token}_${LocalDate.today().ymd}.pdf';
    final bytes = await pdf.save();
    return ExportFileSaver.saveBytes(
      bytes: bytes,
      filename: filename,
      mimeType: 'application/pdf',
    );
  }

  /// Opens the exported PDF in an external viewer app (e.g. Adobe Scan, Drive, Samsung Notes).
  static Future<void> openPdf(ExportFileResult result) =>
      ExportFileSaver.openFile(result, title: 'Open Statement');

  /// Shares the exported PDF via system share sheet (e.g. WhatsApp, Email, Drive).
  static Future<void> sharePdf(ExportFileResult result) =>
      ExportFileSaver.shareFile(result, title: 'Share Statement');
}
