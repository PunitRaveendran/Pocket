import 'dart:convert';
import 'dart:typed_data';

import '../data/models.dart';
import '../domain/trip_splitter.dart';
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

  /// Generates a CSV passbook matching Debit / Credit / Running Balance for a single friend.
  static String toFriendLedgerCsv(FriendPassbook passbook) {
    final buffer = StringBuffer();
    buffer.writeln('Date,Time,Notes,Status,Debit (You Owe),Credit (They Owe You),Running Balance');

    for (final e in passbook.entries) {
      final s = e.split;
      final date = s.localDate.ymd;
      final time = _formatTime(s.occurredAt);
      final note = _escapeCsv(s.note.isNotEmpty ? s.note : 'Split');
      final status = s.isSettled ? 'Settled' : 'Active';
      final debit = e.debitPaise > 0 ? (e.debitPaise / 100).toStringAsFixed(2) : '';
      final credit = e.creditPaise > 0 ? (e.creditPaise / 100).toStringAsFixed(2) : '';
      final bal = (e.runningBalancePaise / 100).toStringAsFixed(2);
      buffer.writeln('$date,$time,$note,$status,$debit,$credit,$bal');
    }

    buffer.writeln(
      'TOTAL,,"${_escapeCsv(passbook.friendName)} Net Balance",,${(passbook.totalDebitPaise / 100).toStringAsFixed(2)},${(passbook.totalCreditPaise / 100).toStringAsFixed(2)},${(passbook.netBalancePaise / 100).toStringAsFixed(2)}',
    );
    return buffer.toString();
  }

  static Future<ExportFileResult> saveFriendLedgerCsv(FriendPassbook passbook) {
    final csv = toFriendLedgerCsv(passbook);
    final token = ExportFileSaver.safeFileToken(passbook.friendName, fallback: 'Friend');
    return saveCsvFile(csv, filename: 'Pocket_Ledger_${token}_${passbook.asOfDate.ymd}.csv');
  }

  /// Generates a complete Trip "Who Owes Whom" CSV with expenses, per-person net balances, and transfers.
  static String toTripSettlementCsv({
    required String tripName,
    required List<TripExpense> expenses,
    required TripSettlementSummary summary,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('Section,Title / From,Paid By / To,Amount (Rupees),Split Among / Details');

    for (final e in expenses) {
      final dt = e.occurredAt;
      final d = '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      final amt = (e.amountPaise / 100).toStringAsFixed(2);
      final among = _escapeCsv(e.splitAmong.join(' & '));
      buffer.writeln('Expense,${_escapeCsv(e.title)},${_escapeCsv(e.paidBy)},$amt,$d ($among)');
    }

    for (final b in summary.balances) {
      final net = (b.netPaise / 100).toStringAsFixed(2);
      final paid = (b.totalPaidPaise / 100).toStringAsFixed(2);
      final share = (b.fairSharePaise / 100).toStringAsFixed(2);
      buffer.writeln('Person Net,${_escapeCsv(b.name)},,$net,Paid $paid / Share $share');
    }

    for (final tr in summary.transfers) {
      final amt = (tr.amountPaise / 100).toStringAsFixed(2);
      buffer.writeln('Settlement,${_escapeCsv(tr.from)},${_escapeCsv(tr.to)},$amt,${_escapeCsv(tr.from)} pays ${_escapeCsv(tr.to)}');
    }

    return buffer.toString();
  }

  static Future<ExportFileResult> saveTripSettlementCsv({
    required String tripName,
    required List<TripExpense> expenses,
    required TripSettlementSummary summary,
  }) {
    final csv = toTripSettlementCsv(tripName: tripName, expenses: expenses, summary: summary);
    final token = ExportFileSaver.safeFileToken(tripName, fallback: 'Trip');
    return saveCsvFile(csv, filename: 'Pocket_Trip_Split_${token}_${LocalDate.today().ymd}.csv');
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
