import 'dart:convert';
import 'dart:typed_data';

import '../data/models.dart';
import 'dates.dart';
import 'export_file_saver.dart';

class LedgerExport {
  const LedgerExport._();

  static String toCsv(Ledger ledger) {
    return toCsvForTxns(ledger, ledger.transactions);
  }

  static String toCycleCsv(Ledger ledger, PayCycle cycle) {
    final txns = ledger.transactions.where((t) => cycle.contains(t.localDate)).toList();
    return toCsvForTxns(ledger, txns, newestFirst: false);
  }

  static String toOutingCsv(
    Ledger ledger, {
    required Outing outing,
    required List<Txn> txns,
  }) {
    return toCsvForTxns(
      ledger,
      txns,
      newestFirst: false,
      fallbackOutingTitle: outing.title,
    );
  }

  static String toCsvForTxns(
    Ledger ledger,
    List<Txn> txns, {
    bool newestFirst = true,
    String? fallbackOutingTitle,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('Date,Time,Bucket,Category,Type,Title/Merchant,Note,Amount (Rupees),Outing');

    final sorted = List<Txn>.from(txns)
      ..sort((a, b) => newestFirst
          ? b.occurredAtMs.compareTo(a.occurredAtMs)
          : a.occurredAtMs.compareTo(b.occurredAtMs));

    for (final t in sorted) {
      final date = t.localDate.ymd;
      final time = _formatTime(t.occurredAt);
      final bucket = t.bucket == Bucket.outing ? 'Outing' : 'Daily';
      final category = _escapeCsv(ledger.categoryById(t.categoryId)?.name ?? 'Misc');
      final type = t.direction == Direction.credit ? 'Credit/Refund' : 'Expense';
      final merchant = _escapeCsv(t.merchant);
      final note = _escapeCsv(t.note);
      final rupees = (t.amountPaise / 100).toStringAsFixed(2);
      final resolvedOuting = t.outingId != null
          ? (ledger.outingById(t.outingId!)?.title ?? fallbackOutingTitle ?? '')
          : (t.bucket == Bucket.outing ? (fallbackOutingTitle ?? '') : '');
      final outing = _escapeCsv(resolvedOuting);

      buffer.writeln('$date,$time,$bucket,$category,$type,$merchant,$note,$rupees,$outing');
    }

    return buffer.toString();
  }

  /// Saves CSV content with UTF-8 BOM to Android Downloads so Excel / Google Sheets
  /// opens it directly with proper character encoding.
  static Future<ExportFileResult> saveCsvFile(String csv, {required String filename}) async {
    final utf8Bytes = utf8.encode(csv);
    // Prefix UTF-8 BOM (EF BB BF) for Excel compatibility
    final bomBytes = Uint8List(3 + utf8Bytes.length);
    bomBytes[0] = 0xEF;
    bomBytes[1] = 0xBB;
    bomBytes[2] = 0xBF;
    bomBytes.setRange(3, bomBytes.length, utf8Bytes);

    return ExportFileSaver.saveBytes(
      bytes: bomBytes,
      filename: filename,
      mimeType: 'text/csv',
    );
  }

  static Future<ExportFileResult> saveCycleCsv(Ledger ledger, PayCycle cycle) {
    final csv = toCycleCsv(ledger, cycle);
    return saveCsvFile(csv, filename: 'Pocket_Statement_${cycle.start.ymd}.csv');
  }

  static Future<ExportFileResult> saveOutingCsv(
    Ledger ledger, {
    required Outing outing,
    required List<Txn> txns,
  }) {
    final csv = toOutingCsv(ledger, outing: outing, txns: txns);
    final token = ExportFileSaver.safeFileToken(outing.title, fallback: 'Outing');
    return saveCsvFile(csv, filename: 'Pocket_Outing_${token}_${outing.localDate.ymd}.csv');
  }

  static String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String _escapeCsv(String value) {
    var v = value;
    // Mitigate spreadsheet formula injection (=, +, -, @, \t)
    if (v.isNotEmpty &&
        (v.startsWith('=') ||
            v.startsWith('+') ||
            v.startsWith('-') ||
            v.startsWith('@') ||
            v.startsWith('\t'))) {
      v = "'$v";
    }
    if (v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r')) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }
}
