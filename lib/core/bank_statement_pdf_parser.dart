import 'dart:math' as math;
import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'dates.dart';

enum PdfStatementLoadStatus {
  success,
  passwordRequired,
  invalidPassword,
  error,
}

enum PdfCreditBehavior {
  refund,
  topUp,
}

class PdfWordItem {
  const PdfWordItem({
    required this.pageIndex,
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.trailingSpace = false,
  });

  final int pageIndex;
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final bool trailingSpace;

  double get width => (right - left).abs();
  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;
}

class PdfStatementTxn {
  const PdfStatementTxn({
    required this.amountPaise,
    required this.isDebit,
    required this.localDate,
    required this.occurredAt,
    required this.merchant,
    required this.note,
    required this.suggestedCategoryId,
    required this.rawDescription,
    required this.fingerprint,
    this.referenceId,
    this.balancePaise,
  });

  final int amountPaise;
  final bool isDebit;
  final LocalDate localDate;
  final DateTime occurredAt;
  final String merchant;
  final String note;
  final String suggestedCategoryId;
  final String rawDescription;
  final String fingerprint;
  final String? referenceId;
  final int? balancePaise;
}

class PdfStatementParseResult {
  const PdfStatementParseResult({
    required this.status,
    this.transactions = const [],
    this.openingBalancePaise,
    this.detectedBankName,
    this.errorMessage,
  });

  final PdfStatementLoadStatus status;
  final List<PdfStatementTxn> transactions;
  final int? openingBalancePaise;
  final String? detectedBankName;
  final String? errorMessage;

  List<PdfStatementTxn> get debits =>
      transactions.where((t) => t.isDebit).toList();

  List<PdfStatementTxn> get credits =>
      transactions.where((t) => !t.isDebit).toList();
}

/// 100% on-device parser for password-protected and plain Indian bank statement PDFs
/// (SBI Account Statements and compatible tabular bank statement PDFs).
class BankStatementPdfParser {
  const BankStatementPdfParser._();

  static final _fullDateRegex = RegExp(
    r'^(\d{1,2})(?:\s*[-/]\s*([A-Za-z]{3,9}|\d{1,2})\s*[-/]\s*(\d{2,4})|\s+([A-Za-z]{3,9})\s+(20\d{2}|19\d{2}))\b',
  );

  static final _partialDateRegex = RegExp(
    r'^(\d{1,2})\s+([A-Za-z]{3,9})\b',
  );

  static final _yearOnlyRegex = RegExp(r'^20\d{2}$');

  static final _amountRegex = RegExp(r'^[\d,]+\.\d{1,2}$');

  static final _sbiUpiDescRegex = RegExp(
    r'(?:TO|BY)\s+TRANSFER[-\s]+UPI/(DR|CR)/(\d{6,20})/([^/]+)(?:/([^/]*))?(?:/([^/]*))?(?:/(.*))?',
    caseSensitive: false,
  );

  static final _genericUpiSlashRegex = RegExp(
    r'UPI/(DR|CR)/(\d{6,20})/([^/]+)(?:/([^/]*))?(?:/([^/]*))?(?:/(.*))?',
    caseSensitive: false,
  );

  static final _impsDescRegex = RegExp(
    r'(?:IMPS|NEFT|RTGS)[/\-*](\d{6,20})[/\-*]([^/\-*]+)',
    caseSensitive: false,
  );

  static final _openingBalanceRegex = RegExp(
    r'(?:Balance\s+as\s+on|Opening\s+Balance).*?([\d,]+\.\d{2})',
    caseSensitive: false,
  );

  static final _statementYearRegex = RegExp(
    r'(?:Account\s+Statement\s+from|Date\s*:)\s*\d{1,2}\s+[A-Za-z]{3,9}\s+(20\d{2})',
    caseSensitive: false,
  );

  /// Loads [bytes] (decrypting with [password] if supplied), extracts word coordinates,
  /// and parses all statement transactions.
  static PdfStatementParseResult loadAndParse(
    Uint8List bytes, {
    String? password,
  }) {
    if (bytes.isEmpty) {
      return const PdfStatementParseResult(
        status: PdfStatementLoadStatus.error,
        errorMessage: 'The selected PDF file is empty.',
      );
    }

    final trimmedPwd = password?.trim() ?? '';
    sf.PdfDocument? document;
    try {
      document = sf.PdfDocument(
        inputBytes: bytes,
        password: trimmedPwd.isNotEmpty ? trimmedPwd : null,
      );

      if (document.pages.count == 0) {
        return const PdfStatementParseResult(
          status: PdfStatementLoadStatus.error,
          errorMessage: 'This PDF contains no pages.',
        );
      }

      final extractor = sf.PdfTextExtractor(document);
      final words = <PdfWordItem>[];

      for (var pageIdx = 0; pageIdx < document.pages.count; pageIdx++) {
        final lines = extractor.extractTextLines(
          startPageIndex: pageIdx,
          endPageIndex: pageIdx,
        );
        for (final line in lines) {
          final rawLineText = line.text;
          final lineTrailingSpace = rawLineText.endsWith(' ');
          final wc = line.wordCollection;
          if (wc.isNotEmpty) {
            for (var i = 0; i < wc.length; i++) {
              final w = wc[i];
              final t = w.text.trim();
              if (t.isEmpty) continue;
              final b = w.bounds;
              final isLastWord = i == wc.length - 1;
              words.add(
                PdfWordItem(
                  pageIndex: pageIdx,
                  text: t,
                  left: b.left,
                  top: b.top,
                  right: b.right,
                  bottom: b.bottom,
                  trailingSpace: isLastWord && lineTrailingSpace,
                ),
              );
            }
          } else {
            final t = rawLineText.trim();
            if (t.isEmpty) continue;
            final b = line.bounds;
            words.add(
              PdfWordItem(
                pageIndex: pageIdx,
                text: t,
                left: b.left,
                top: b.top,
                right: b.right,
                bottom: b.bottom,
                trailingSpace: lineTrailingSpace,
              ),
            );
          }
        }
      }

      if (words.isNotEmpty) {
        final parsed = parseWords(words);
        if (parsed.transactions.isNotEmpty) {
          return parsed;
        }
      }

      // Plain text fallback if coordinate extraction returned no table rows
      final plainText = extractor.extractText();
      return parsePlainText(plainText);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      final isPasswordError = msg.contains('password') ||
          msg.contains('encrypt') ||
          msg.contains('decrypt') ||
          msg.contains('security') ||
          msg.contains('invalid key') ||
          msg.contains('cryptography') ||
          msg.contains('cannot open');
      if (isPasswordError) {
        if (trimmedPwd.isEmpty) {
          return const PdfStatementParseResult(
            status: PdfStatementLoadStatus.passwordRequired,
            errorMessage: 'This PDF is password protected. Enter the password to unlock it.',
          );
        }
        return const PdfStatementParseResult(
          status: PdfStatementLoadStatus.invalidPassword,
          errorMessage: 'Incorrect PDF password. Please check and try again.',
        );
      }
      return PdfStatementParseResult(
        status: PdfStatementLoadStatus.error,
        errorMessage: 'Could not read PDF statement: $e',
      );
    } finally {
      document?.dispose();
    }
  }

  /// Parses structured [PdfWordItem] tokens using table header column geometry.
  static PdfStatementParseResult parseWords(List<PdfWordItem> words) {
    if (words.isEmpty) {
      return const PdfStatementParseResult(
        status: PdfStatementLoadStatus.success,
        transactions: [],
      );
    }

    // Group words by page
    final byPage = <int, List<PdfWordItem>>{};
    for (final w in words) {
      byPage.putIfAbsent(w.pageIndex, () => []).add(w);
    }
    final pageIndices = byPage.keys.toList()..sort();

    // Inspect page 0 metadata (opening balance, statement year, bank name)
    final allText = words.map((w) => w.text).join(' ');
    final detectedBank = _detectBankName(allText);
    int? openingBalancePaise;
    int fallbackYear = DateTime.now().year;

    final firstPageLines = _clusterVisualLines(byPage[pageIndices.first]!);
    for (final line in firstPageLines) {
      final lineStr = _joinLineWords(line);
      if (openingBalancePaise == null) {
        final obMatch = _openingBalanceRegex.firstMatch(lineStr);
        if (obMatch != null && obMatch.group(1) != null) {
          openingBalancePaise = _parseAmountToPaise(obMatch.group(1)!);
        }
      }
      final yrMatch = _statementYearRegex.firstMatch(lineStr);
      if (yrMatch != null && yrMatch.group(1) != null) {
        fallbackYear = int.tryParse(yrMatch.group(1)!) ?? fallbackYear;
      }
    }

    _TableLayout? activeLayout;
    final rawRows = <_RawTableRow>[];

    for (final pageIdx in pageIndices) {
      final pageWords = byPage[pageIdx]!;
      final visualLines = _clusterVisualLines(pageWords);

      // Look for a table header on this page
      final headerDetection = _detectTableLayout(visualLines);
      if (headerDetection != null) {
        activeLayout = headerDetection.layout;
      }
      if (activeLayout == null) continue;

      final headerBottomY = headerDetection?.headerBottomY ?? -1.0;

      // Track description wrap edge for smarter space vs mid-word joining
      var descMaxRight = 0.0;
      for (final line in visualLines) {
        if (headerBottomY > 0 && line.first.top <= headerBottomY + 2) continue;
        final descWords = line
            .where((w) =>
                w.centerX >= activeLayout!.descMinX &&
                w.centerX <= activeLayout.descMaxX)
            .toList();
        if (descWords.isNotEmpty) {
          final r = descWords.map((w) => w.right).reduce((a, b) => a > b ? a : b);
          if (r > descMaxRight) descMaxRight = r;
        }
      }

      _RawRowBuilder? currentRow;
      for (final line in visualLines) {
        final lineTop = line.first.top;
        if (headerBottomY > 0 && lineTop <= headerBottomY + 2) continue;

        final fullLineText = _joinLineWords(line).trim();
        if (_isHeaderOrFooterLine(fullLineText)) {
          continue;
        }

        // Partition line words into columns
        final txnDateWords = <PdfWordItem>[];
        final descWords = <PdfWordItem>[];
        final refWords = <PdfWordItem>[];
        final numericWords = <PdfWordItem>[];

        for (final w in line) {
          if (w.centerX <= activeLayout.txnDateMaxX) {
            txnDateWords.add(w);
          } else if (activeLayout.valueDateMaxX != null &&
              w.centerX <= activeLayout.valueDateMaxX!) {
            // Value Date column - skip from description
          } else if (w.centerX >= activeLayout.descMinX &&
              w.centerX <= activeLayout.descMaxX) {
            descWords.add(w);
          } else if (activeLayout.refMaxX != null &&
              w.centerX > activeLayout.descMaxX &&
              w.centerX <= activeLayout.refMaxX!) {
            refWords.add(w);
          } else if (w.centerX >= activeLayout.numericMinX) {
            numericWords.add(w);
          }
        }

        final dateCellText = _joinLineWords(txnDateWords).trim();
        final startsNewDate = _isRowDateStart(dateCellText);

        if (startsNewDate) {
          if (currentRow != null) {
            rawRows.add(currentRow.build(descMaxRight));
          }
          currentRow = _RawRowBuilder(
            dateTokens: [dateCellText],
            descLines: descWords.isNotEmpty ? [descWords] : [],
            refTokens: refWords.map((w) => w.text).toList(),
            numericWords: List.of(numericWords),
            layout: activeLayout,
          );
        } else if (currentRow != null) {
          if (dateCellText.isNotEmpty && _yearOnlyRegex.hasMatch(dateCellText)) {
            currentRow.dateTokens.add(dateCellText);
          }
          if (descWords.isNotEmpty) {
            currentRow.descLines.add(descWords);
          }
          if (refWords.isNotEmpty) {
            currentRow.refTokens.addAll(refWords.map((w) => w.text));
          }
          if (numericWords.isNotEmpty) {
            currentRow.numericWords.addAll(numericWords);
          }
        }
      }

      if (currentRow != null) {
        rawRows.add(currentRow.build(descMaxRight));
      }
    }

    final txns = _finalizeRows(
      rawRows,
      openingBalancePaise: openingBalancePaise,
      fallbackYear: fallbackYear,
    );

    return PdfStatementParseResult(
      status: PdfStatementLoadStatus.success,
      transactions: txns,
      openingBalancePaise: openingBalancePaise,
      detectedBankName: detectedBank,
    );
  }

  /// Plain-text fallback parser for statements without positional extraction.
  static PdfStatementParseResult parsePlainText(String text) {
    if (text.trim().isEmpty) {
      return const PdfStatementParseResult(
        status: PdfStatementLoadStatus.success,
        transactions: [],
      );
    }

    final detectedBank = _detectBankName(text);
    int? openingBalancePaise;
    final obMatch = _openingBalanceRegex.firstMatch(text);
    if (obMatch != null && obMatch.group(1) != null) {
      openingBalancePaise = _parseAmountToPaise(obMatch.group(1)!);
    }
    var fallbackYear = DateTime.now().year;
    final yrMatch = _statementYearRegex.firstMatch(text);
    if (yrMatch != null && yrMatch.group(1) != null) {
      fallbackYear = int.tryParse(yrMatch.group(1)!) ?? fallbackYear;
    }

    final lines = text
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final rawRows = <_RawTableRow>[];
    final rowStartRegex = RegExp(
      r'^(\d{1,2}\s+[A-Za-z]{3,9}(?:\s+\d{2,4})?|\d{1,2}[-/]\d{1,2}[-/]\d{2,4})\b(.*)$',
    );

    String? currentDate;
    final currentDescParts = <String>[];
    final currentAmounts = <String>[];

    void flushCurrent() {
      if (currentDate == null || currentAmounts.isEmpty) return;
      final desc = currentDescParts.join(' ').trim();
      if (desc.isEmpty) return;

      int? balancePaise;
      int? amountPaise;
      if (currentAmounts.length >= 2) {
        amountPaise = _parseAmountToPaise(currentAmounts[currentAmounts.length - 2]);
        balancePaise = _parseAmountToPaise(currentAmounts.last);
      } else {
        amountPaise = _parseAmountToPaise(currentAmounts.first);
      }
      if (amountPaise == null || amountPaise <= 0) return;

      bool? isDebit;
      final lowerDesc = desc.toLowerCase();
      if (lowerDesc.contains('upi/dr/') || lowerDesc.contains('to transfer')) {
        isDebit = true;
      } else if (lowerDesc.contains('upi/cr/') || lowerDesc.contains('by transfer')) {
        isDebit = false;
      }

      rawRows.add(
        _RawTableRow(
          dateText: currentDate,
          description: desc,
          refText: '',
          debitPaise: isDebit == true ? amountPaise : null,
          creditPaise: isDebit == false ? amountPaise : null,
          ambiguousAmountPaise: isDebit == null ? amountPaise : null,
          balancePaise: balancePaise,
        ),
      );
    }

    final inlineAmountRegex = RegExp(r'\b([\d,]+\.\d{2})\b');
    for (final line in lines) {
      if (_isHeaderOrFooterLine(line)) continue;
      final m = rowStartRegex.firstMatch(line);
      if (m != null) {
        flushCurrent();
        currentDate = m.group(1)!.trim();
        currentDescParts.clear();
        currentAmounts.clear();
        var rest = m.group(2)?.trim() ?? '';
        // Strip leading repeated Value Date
        final valueDateMatch = rowStartRegex.firstMatch(rest);
        if (valueDateMatch != null) {
          rest = valueDateMatch.group(2)?.trim() ?? '';
        }
        for (final am in inlineAmountRegex.allMatches(rest)) {
          currentAmounts.add(am.group(1)!);
        }
        final descPart = rest.replaceAll(inlineAmountRegex, ' ').trim();
        if (descPart.isNotEmpty) currentDescParts.add(descPart);
      } else if (currentDate != null) {
        if (_yearOnlyRegex.hasMatch(line)) {
          currentDate = '$currentDate $line';
        } else {
          for (final am in inlineAmountRegex.allMatches(line)) {
            currentAmounts.add(am.group(1)!);
          }
          final descPart = line.replaceAll(inlineAmountRegex, ' ').trim();
          if (descPart.isNotEmpty) currentDescParts.add(descPart);
        }
      }
    }
    flushCurrent();

    final txns = _finalizeRows(
      rawRows,
      openingBalancePaise: openingBalancePaise,
      fallbackYear: fallbackYear,
    );

    return PdfStatementParseResult(
      status: PdfStatementLoadStatus.success,
      transactions: txns,
      openingBalancePaise: openingBalancePaise,
      detectedBankName: detectedBank,
    );
  }

  static List<PdfStatementTxn> _finalizeRows(
    List<_RawTableRow> rawRows, {
    required int? openingBalancePaise,
    required int fallbackYear,
  }) {
    final result = <PdfStatementTxn>[];
    var prevBalance = openingBalancePaise;
    var activeYear = fallbackYear;
    final perDateCounts = <String, int>{};
    final perFingerprintCounts = <String, int>{};

    for (final row in rawRows) {
      final parsedDate = _parseStatementDate(row.dateText, fallbackYear: activeYear);
      if (parsedDate == null) continue;
      activeYear = parsedDate.year;

      var amountPaise = row.debitPaise ?? row.creditPaise ?? row.ambiguousAmountPaise;
      bool? isDebit;
      if (row.debitPaise != null && row.creditPaise == null) {
        isDebit = true;
      } else if (row.creditPaise != null && row.debitPaise == null) {
        isDebit = false;
      }

      // Cross-check with running balance delta if available
      if (prevBalance != null && row.balancePaise != null) {
        final diff = row.balancePaise! - prevBalance;
        if (amountPaise != null) {
          if (diff == -amountPaise) {
            isDebit = true;
          } else if (diff == amountPaise) {
            isDebit = false;
          }
        } else if (diff != 0) {
          amountPaise = diff.abs();
          isDebit = diff < 0;
        }
      }

      // Fallback direction from description keywords
      if (isDebit == null) {
        final lower = row.description.toLowerCase();
        if (lower.contains('upi/cr/') ||
            lower.contains('by transfer') ||
            lower.contains('credit') ||
            lower.contains('refund') ||
            lower.contains('deposit')) {
          isDebit = false;
        } else {
          isDebit = true;
        }
      }

      if (row.balancePaise != null) {
        prevBalance = row.balancePaise;
      }

      if (amountPaise == null || amountPaise <= 0) continue;

      final extracted = _extractMerchantAndNote(
        row.description,
        refText: row.refText,
        isDebit: isDebit,
      );

      final dateKey = parsedDate.ymd;
      final daySeq = perDateCounts[dateKey] ?? 0;
      perDateCounts[dateKey] = daySeq + 1;

      // Preserve chronological/statement order within the exact calendar date
      final occurredAt = DateTime(
        parsedDate.year,
        parsedDate.month,
        parsedDate.day,
        12,
        0,
        0,
      ).add(Duration(seconds: daySeq));

      final baseFp = (extracted.referenceId != null && extracted.referenceId!.isNotEmpty)
          ? 'utr:${extracted.referenceId}:${isDebit ? 'd' : 'c'}:$amountPaise'
          : 'row:$dateKey:${isDebit ? 'd' : 'c'}:$amountPaise:${row.balancePaise ?? 0}:${extracted.merchant.toLowerCase()}';
      final fpSeq = perFingerprintCounts[baseFp] ?? 0;
      perFingerprintCounts[baseFp] = fpSeq + 1;
      final fingerprint = fpSeq == 0 ? baseFp : '$baseFp#$fpSeq';

      final categoryId = _inferCategoryId(
        merchant: extracted.merchant,
        note: extracted.note,
        isDebit: isDebit,
      );

      result.add(
        PdfStatementTxn(
          amountPaise: amountPaise,
          isDebit: isDebit,
          localDate: parsedDate,
          occurredAt: occurredAt,
          merchant: extracted.merchant,
          note: extracted.note,
          suggestedCategoryId: categoryId,
          referenceId: extracted.referenceId,
          balancePaise: row.balancePaise,
          rawDescription: row.description,
          fingerprint: fingerprint,
        ),
      );
    }

    return result;
  }

  static ({String merchant, String note, String? referenceId}) _extractMerchantAndNote(
    String rawDesc, {
    required String refText,
    required bool isDebit,
  }) {
    final cleanDesc = rawDesc.replaceAll(RegExp(r'\s+'), ' ').trim();

    // 1. SBI / standard Indian bank UPI format:
    //    TO TRANSFER-UPI/DR/631093727539/LEELA K /CIUB/eze0331378/dairy-
    //    BY TRANSFER-UPI/CR/631216838737/PARTHSA/SBIN/bajadparth/chips-
    final upiMatch = _sbiUpiDescRegex.firstMatch(cleanDesc) ??
        _genericUpiSlashRegex.firstMatch(cleanDesc);
    if (upiMatch != null) {
      final utr = upiMatch.group(2)?.trim();
      final rawName = upiMatch.group(3)?.trim() ?? '';
      final rawVpa = upiMatch.group(5)?.trim() ?? '';
      final rawRemark = upiMatch.group(6)?.trim() ?? '';

      var merchant = _formatMerchantName(rawName);
      if (merchant.isEmpty && rawVpa.isNotEmpty) {
        merchant = _formatMerchantName(rawVpa.split('@').first);
      }
      if (merchant.isEmpty) {
        merchant = isDebit ? 'UPI Spend' : 'UPI Credit';
      }

      final remark = _cleanUpiRemark(rawRemark);
      final note = remark.isNotEmpty ? remark : 'Bank Statement';
      return (merchant: merchant, note: note, referenceId: utr);
    }

    // 2. Dash-separated UPI (HDFC/ICICI/Axis): UPI-MERCHANT-VPA-RRN-REMARK
    if (cleanDesc.toUpperCase().startsWith('UPI-') ||
        cleanDesc.toUpperCase().startsWith('UPI/')) {
      final parts = cleanDesc
          .split(RegExp(r'[-/]'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.length >= 2) {
        String? utr;
        String? candidateName;
        for (var i = 1; i < parts.length; i++) {
          final p = parts[i];
          if (RegExp(r'^\d{10,18}$').hasMatch(p)) {
            utr ??= p;
          } else if (candidateName == null &&
              p.toUpperCase() != 'DR' &&
              p.toUpperCase() != 'CR' &&
              !p.contains('@') &&
              p.length >= 2) {
            candidateName = p;
          }
        }
        final merchant = _formatMerchantName(candidateName ?? '');
        if (merchant.isNotEmpty) {
          return (
            merchant: merchant,
            note: 'Bank Statement',
            referenceId: utr ?? (refText.isNotEmpty ? refText : null),
          );
        }
      }
    }

    // 3. IMPS / NEFT / RTGS
    final transferMatch = _impsDescRegex.firstMatch(cleanDesc);
    if (transferMatch != null) {
      final ref = transferMatch.group(1)?.trim();
      final name = _formatMerchantName(transferMatch.group(2) ?? '');
      if (name.isNotEmpty) {
        return (
          merchant: name,
          note: 'Bank Transfer',
          referenceId: ref ?? (refText.isNotEmpty ? refText : null),
        );
      }
    }

    // 4. ATM / Cash Withdrawal
    final upper = cleanDesc.toUpperCase();
    if (upper.contains('ATM') &&
        (upper.contains('WDL') || upper.contains('WITHDRAWAL') || upper.contains('CASH'))) {
      return (
        merchant: 'ATM Withdrawal',
        note: 'Bank Statement',
        referenceId: _extractTrailingRef(cleanDesc, refText),
      );
    }

    // 5. Generic cleaned fallback
    var stripped = cleanDesc
        .replaceAll(RegExp(r'^(?:TO|BY)\s+TRANSFER[-\s]*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\b\d{10,20}\b'), '')
        .replaceAll(RegExp(r'[-/|]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (stripped.length > 40) {
      stripped = stripped.substring(0, 40).trim();
    }
    final merchant = stripped.isNotEmpty
        ? _formatMerchantName(stripped)
        : (isDebit ? 'Bank Spend' : 'Bank Credit');

    return (
      merchant: merchant,
      note: 'Bank Statement',
      referenceId: _extractTrailingRef(cleanDesc, refText),
    );
  }

  static String? _extractTrailingRef(String desc, String refText) {
    if (refText.trim().isNotEmpty) return refText.trim();
    final m = RegExp(r'\b(\d{10,20})\b').firstMatch(desc);
    return m?.group(1);
  }

  static String _formatMerchantName(String raw) {
    var s = raw.replaceAll(RegExp(r'[_]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(RegExp(r'^[-./]+|[-./]+$'), '').trim();
    if (s.isEmpty) return '';

    // Preserve natural mixed-case names like "Karthika" while title-casing ALL-CAPS bank names
    final hasLower = RegExp(r'[a-z]').hasMatch(s);
    final hasUpper = RegExp(r'[A-Z]').hasMatch(s);
    if (hasLower && hasUpper) {
      return s;
    }

    final words = s.split(' ');
    return words.map((w) {
      if (w.isEmpty) return '';
      if (w.length == 1) return w.toUpperCase();
      return '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
    }).join(' ');
  }

  static String _cleanUpiRemark(String raw) {
    var s = raw.trim();
    // SBI appends a trailing '-' and sometimes spans multiple slash segments
    s = s.replaceAll(RegExp(r'[-/\s]+$'), '').trim();
    if (s.isEmpty) return '';

    final lower = s.toLowerCase();
    const genericRemarks = {
      'upi',
      'upi p',
      'upi pay',
      'upi payment',
      'up',
      'u',
      'payment',
      'pay',
      'paid',
      'sent using payt',
      'sent using paytm',
      'sent from phonepe',
      'na',
      'n/a',
      'transfer',
    };
    if (genericRemarks.contains(lower)) return '';
    if (lower.startsWith('upi-')) return '';
    if (RegExp(r'^\d+$').hasMatch(s)) return '';
    return s;
  }

  static String _inferCategoryId({
    required String merchant,
    required String note,
    required bool isDebit,
  }) {
    if (!isDebit) return 'misc';
    final hay = '${merchant.toLowerCase()} ${note.toLowerCase()}';

    const snacksKeywords = [
      'chai',
      'tea',
      'coffee',
      'samos',
      'chips',
      'munch',
      'lemon',
      'juice',
      'snack',
      'bakery',
      'cake',
      'ice',
      'sweet',
      'chocol',
      'biscuit',
      'puff',
      'vada',
      'coke',
      'pepsi',
      'kurkure',
      'lays',
    ];
    for (final kw in snacksKeywords) {
      if (hay.contains(kw)) return 'snacks';
    }

    const foodKeywords = [
      'swiggy',
      'zomato',
      'canteen',
      'mess',
      'food',
      'biryani',
      'dosa',
      'idli',
      'thali',
      'hotel',
      'restaur',
      'cafe',
      'dairy',
      'milk',
      'egg',
      'bread',
      'paneer',
      'lunch',
      'dinner',
      'breakfast',
      'pizza',
      'burger',
      'eat',
      'kitchen',
      'dhaba',
    ];
    for (final kw in foodKeywords) {
      if (hay.contains(kw)) return 'food';
    }

    const studyKeywords = [
      'xerox',
      'print',
      'book',
      'stationery',
      'notebook',
      'pen',
      'lab',
      'exam',
      'college',
      'library',
      'tuition',
      'udemy',
      'coursera',
      'campus',
    ];
    for (final kw in studyKeywords) {
      if (hay.contains(kw)) return 'study';
    }

    return 'misc';
  }

  static List<List<PdfWordItem>> _clusterVisualLines(List<PdfWordItem> words) {
    if (words.isEmpty) return const [];
    final sorted = List<PdfWordItem>.from(words)
      ..sort((a, b) {
        final dy = a.top.compareTo(b.top);
        if (dy != 0) return dy;
        return a.left.compareTo(b.left);
      });

    final lines = <List<PdfWordItem>>[];
    var currentLine = <PdfWordItem>[sorted.first];
    var bandTop = sorted.first.top;

    for (var i = 1; i < sorted.length; i++) {
      final w = sorted[i];
      if ((w.top - bandTop).abs() <= 4.5) {
        currentLine.add(w);
      } else {
        currentLine.sort((a, b) => a.left.compareTo(b.left));
        lines.add(currentLine);
        currentLine = [w];
        bandTop = w.top;
      }
    }
    currentLine.sort((a, b) => a.left.compareTo(b.left));
    lines.add(currentLine);
    return lines;
  }

  static String _joinLineWords(List<PdfWordItem> words) {
    if (words.isEmpty) return '';
    final buf = StringBuffer();
    for (var i = 0; i < words.length; i++) {
      if (i > 0) buf.write(' ');
      buf.write(words[i].text);
    }
    return buf.toString();
  }

  static _HeaderDetection? _detectTableLayout(List<List<PdfWordItem>> visualLines) {
    for (var i = 0; i < visualLines.length; i++) {
      final firstLineStr = _joinLineWords(visualLines[i]).trim();
      if (RegExp(r'^\d{1,2}\s+[A-Za-z]{3}').hasMatch(firstLineStr)) {
        continue;
      }

      final band = <PdfWordItem>[...visualLines[i]];
      // Header labels like "Txn Date" / "Value\nDate" / "Ref No./Cheque\nNo." can wrap across 2 tight lines
      for (var k = 1; k <= 2 && i + k < visualLines.length; k++) {
        final nextLine = visualLines[i + k];
        if ((nextLine.first.top - band.first.top).abs() > 16.0) break;
        final nextStr = _joinLineWords(nextLine).trim();
        if (RegExp(r'^\d{1,2}\s+[A-Za-z]{3}').hasMatch(nextStr)) break;
        band.addAll(nextLine);
      }

      final joined = _joinLineWords(band).toLowerCase();
      final hasDate = joined.contains('date');
      final hasDesc = joined.contains('description') ||
          joined.contains('particulars') ||
          joined.contains('narration');
      final hasMoneyCol = joined.contains('debit') ||
          joined.contains('credit') ||
          joined.contains('withdrawal') ||
          joined.contains('deposit');
      if (!hasDate || !hasDesc || !hasMoneyCol) continue;

      final sortedBand = List<PdfWordItem>.from(band)
        ..sort((a, b) => a.left.compareTo(b.left));

      PdfWordItem? txnAnchor;
      PdfWordItem? valueAnchor;
      PdfWordItem? descAnchor;
      PdfWordItem? refAnchor;
      PdfWordItem? debitAnchor;
      PdfWordItem? creditAnchor;
      PdfWordItem? balanceAnchor;

      for (final w in sortedBand) {
        final lw = w.text.toLowerCase();
        if (txnAnchor == null &&
            (lw == 'txn' || lw == 'tran' || lw == 'transaction' || lw == 'date')) {
          txnAnchor = w;
        } else if (valueAnchor == null && lw == 'value') {
          valueAnchor = w;
        } else if (descAnchor == null &&
            (lw.contains('description') ||
                lw.contains('particular') ||
                lw.contains('narration'))) {
          descAnchor = w;
        } else if (refAnchor == null &&
            (lw.startsWith('ref') || lw.startsWith('chq') || lw.startsWith('cheque'))) {
          refAnchor = w;
        } else if (debitAnchor == null &&
            (lw == 'debit' || lw.contains('withdrawal') || lw == 'dr')) {
          debitAnchor = w;
        } else if (creditAnchor == null &&
            (lw == 'credit' || lw.contains('deposit') || lw == 'cr')) {
          creditAnchor = w;
        } else if (balanceAnchor == null && lw.contains('balance')) {
          balanceAnchor = w;
        }
      }

      if (txnAnchor == null || descAnchor == null || (debitAnchor == null && creditAnchor == null)) {
        continue;
      }

      final txnDateMaxX = valueAnchor != null
          ? valueAnchor.left - 3.0
          : descAnchor.left - 3.0;

      final double descMinX = descAnchor.left - 4.0;

      final double descMaxX;
      if (refAnchor != null) {
        descMaxX = refAnchor.left - 4.0;
      } else {
        final moneyLeft = (debitAnchor ?? creditAnchor!).left;
        final moneyRight = (debitAnchor ?? creditAnchor!).right;
        final lower = descAnchor.left + 40.0;
        final upper = math.max(lower, moneyLeft - 4.0);
        descMaxX = (moneyRight - 75.0).clamp(lower, upper);
      }

      final double? valueDateMaxX = valueAnchor != null ? descAnchor.left - 4.0 : null;
      final double? refMaxX;
      if (refAnchor != null) {
        final moneyLeft = (debitAnchor ?? creditAnchor!).left;
        final upper = math.max(refAnchor.right + 4.0, moneyLeft - 4.0);
        final lower = math.min(refAnchor.right + 10.0, upper);
        refMaxX = (moneyLeft - 42.0).clamp(lower, upper);
      } else {
        refMaxX = null;
      }

      final debitRightX = debitAnchor?.right;
      final creditRightX = creditAnchor?.right;
      final balanceRightX = balanceAnchor?.right;

      final numericMinX = refMaxX != null
          ? refMaxX + 0.1
          : descMaxX + 0.1;

      final bottomY = band.map((w) => w.bottom).reduce((a, b) => a > b ? a : b);

      return _HeaderDetection(
        headerBottomY: bottomY,
        layout: _TableLayout(
          txnDateMaxX: txnDateMaxX,
          valueDateMaxX: valueDateMaxX,
          descMinX: descMinX,
          descMaxX: descMaxX,
          refMaxX: refMaxX,
          numericMinX: numericMinX,
          debitRightX: debitRightX,
          creditRightX: creditRightX,
          balanceRightX: balanceRightX,
        ),
      );
    }
    return null;
  }

  static bool _isRowDateStart(String text) {
    final t = text.trim();
    if (t.isEmpty) return false;
    return _fullDateRegex.hasMatch(t) || _partialDateRegex.hasMatch(t);
  }

  static bool _isHeaderOrFooterLine(String line) {
    if (line.isEmpty) return true;
    final lower = line.toLowerCase();
    if (lower.startsWith('page ') && lower.contains(' of ')) return true;
    if (lower.contains('this is a computer generated') ||
        lower.contains('computer generated statement') ||
        lower.contains('does not require any signature')) {
      return true;
    }
    if (lower.contains('txn date') && lower.contains('description')) return true;
    if (lower.startsWith('brought forward') || lower.startsWith('carried forward')) {
      return true;
    }
    return false;
  }

  static int? _parseAmountToPaise(String raw) {
    final cleaned = raw.replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    final parts = cleaned.split('.');
    if (parts.length > 2) return null;
    final rupees = int.tryParse(parts[0]);
    if (rupees == null || rupees < 0) return null;
    if (parts.length == 1) return rupees * 100;
    var paiseStr = parts[1];
    if (paiseStr.isEmpty) return rupees * 100;
    if (paiseStr.length == 1) paiseStr = '${paiseStr}0';
    if (paiseStr.length > 2) paiseStr = paiseStr.substring(0, 2);
    final paise = int.tryParse(paiseStr);
    if (paise == null || paise < 0) return null;
    return rupees * 100 + paise;
  }

  static LocalDate? _parseStatementDate(String raw, {required int fallbackYear}) {
    final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return null;

    final full = _fullDateRegex.firstMatch(clean);
    if (full != null) {
      final day = int.tryParse(full.group(1)!);
      final monthStr = full.group(2) ?? full.group(4);
      final yearStr = full.group(3) ?? full.group(5);
      if (monthStr == null || yearStr == null) return null;
      final month = _parseMonth(monthStr);
      var year = int.tryParse(yearStr);
      if (day == null || month == null || year == null) return null;
      if (year < 100) year += 2000;
      return _safeLocalDate(year, month, day);
    }

    final partial = _partialDateRegex.firstMatch(clean);
    if (partial != null) {
      final day = int.tryParse(partial.group(1)!);
      final month = _parseMonth(partial.group(2)!);
      if (day == null || month == null) return null;
      // Check if a 4-digit year appears right after (e.g. wrapped "11 Nov 2026")
      final rest = clean.substring(partial.end).trim();
      final yrMatch = RegExp(r'^(20\d{2})\b').firstMatch(rest);
      final year = yrMatch != null ? (int.tryParse(yrMatch.group(1)!) ?? fallbackYear) : fallbackYear;
      return _safeLocalDate(year, month, day);
    }

    return null;
  }

  static LocalDate? _safeLocalDate(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return LocalDate(year, month, day);
  }

  static int? _parseMonth(String token) {
    final asInt = int.tryParse(token);
    if (asInt != null && asInt >= 1 && asInt <= 12) return asInt;
    switch (token.toLowerCase().substring(0, token.length.clamp(0, 3))) {
      case 'jan':
        return 1;
      case 'feb':
        return 2;
      case 'mar':
        return 3;
      case 'apr':
        return 4;
      case 'may':
        return 5;
      case 'jun':
        return 6;
      case 'jul':
        return 7;
      case 'aug':
        return 8;
      case 'sep':
        return 9;
      case 'oct':
        return 10;
      case 'nov':
        return 11;
      case 'dec':
        return 12;
      default:
        return null;
    }
  }

  static String? _detectBankName(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('sbin0') || lower.contains('state bank of india') || lower.contains('sbi')) {
      return 'State Bank of India';
    }
    if (lower.contains('hdfc')) return 'HDFC Bank';
    if (lower.contains('icic')) return 'ICICI Bank';
    if (lower.contains('axis') || lower.contains('utib')) return 'Axis Bank';
    if (lower.contains('kotak')) return 'Kotak Mahindra Bank';
    if (lower.contains('slice')) return 'Slice Bank';
    return null;
  }
}

class _TableLayout {
  const _TableLayout({
    required this.txnDateMaxX,
    required this.valueDateMaxX,
    required this.descMinX,
    required this.descMaxX,
    required this.refMaxX,
    required this.numericMinX,
    required this.debitRightX,
    required this.creditRightX,
    required this.balanceRightX,
  });

  final double txnDateMaxX;
  final double? valueDateMaxX;
  final double descMinX;
  final double descMaxX;
  final double? refMaxX;
  final double numericMinX;
  final double? debitRightX;
  final double? creditRightX;
  final double? balanceRightX;
}

class _HeaderDetection {
  const _HeaderDetection({
    required this.headerBottomY,
    required this.layout,
  });

  final double headerBottomY;
  final _TableLayout layout;
}

class _RawTableRow {
  const _RawTableRow({
    required this.dateText,
    required this.description,
    required this.refText,
    this.debitPaise,
    this.creditPaise,
    this.ambiguousAmountPaise,
    this.balancePaise,
  });

  final String dateText;
  final String description;
  final String refText;
  final int? debitPaise;
  final int? creditPaise;
  final int? ambiguousAmountPaise;
  final int? balancePaise;
}

class _RawRowBuilder {
  _RawRowBuilder({
    required this.dateTokens,
    required this.descLines,
    required this.refTokens,
    required this.numericWords,
    required this.layout,
  });

  final List<String> dateTokens;
  final List<List<PdfWordItem>> descLines;
  final List<String> refTokens;
  final List<PdfWordItem> numericWords;
  final _TableLayout layout;

  _RawTableRow build(double descMaxRight) {
    final desc = _joinWrappedDescriptionLines(descLines, descMaxRight);

    int? debitPaise;
    int? creditPaise;
    int? balancePaise;

    for (final w in numericWords) {
      final clean = w.text.replaceAll(RegExp(r'^(?:₹|Rs\.?|INR)\s*', caseSensitive: false), '').trim();
      if (!BankStatementPdfParser._amountRegex.hasMatch(clean)) continue;
      final paise = BankStatementPdfParser._parseAmountToPaise(clean);
      if (paise == null) continue;

      final col = _classifyNumericColumn(w, layout);
      if (col == _NumericCol.debit) {
        debitPaise ??= paise;
      } else if (col == _NumericCol.credit) {
        creditPaise ??= paise;
      } else if (col == _NumericCol.balance) {
        balancePaise = paise;
      }
    }

    return _RawTableRow(
      dateText: dateTokens.join(' '),
      description: desc,
      refText: refTokens.join(' ').trim(),
      debitPaise: debitPaise,
      creditPaise: creditPaise,
      balancePaise: balancePaise,
    );
  }

  static String _joinWrappedDescriptionLines(
    List<List<PdfWordItem>> lines,
    double descMaxRight,
  ) {
    if (lines.isEmpty) return '';

    final buf = StringBuffer();
    for (var i = 0; i < lines.length; i++) {
      final lineWords = lines[i];
      if (lineWords.isEmpty) continue;
      final lineText = lineWords.map((w) => w.text).join(' ');
      if (i == 0) {
        buf.write(lineText);
        continue;
      }

      final prevWords = lines[i - 1];
      final prevText = prevWords.map((w) => w.text).join(' ');
      final prevRight = prevWords.last.right;
      final prevLeft = prevWords.first.left;
      final prevTrailingSpace = prevWords.last.trailingSpace;
      final avgCharWidth =
          prevText.isNotEmpty ? (prevRight - prevLeft).abs() / prevText.length : 5.0;

      final endsWithConnector = prevText.endsWith('-') || prevText.endsWith('/');
      final startsWithConnector = lineText.startsWith('/') || lineText.startsWith('-');
      final stoppedBeforeEdge =
          descMaxRight > 0 && (descMaxRight - prevRight) > (avgCharWidth * 1.1);
      final singleInitialWrap = RegExp(r'[A-Za-z]{2,}$').hasMatch(prevText) &&
          RegExp(r'^[A-Za-z]\s+/').hasMatch(lineText);

      if (endsWithConnector || startsWithConnector) {
        buf.write(lineText);
      } else if (prevTrailingSpace || stoppedBeforeEdge || singleInitialWrap) {
        buf.write(' ');
        buf.write(lineText);
      } else {
        buf.write(lineText);
      }
    }
    return buf.toString().trim();
  }

  static _NumericCol _classifyNumericColumn(PdfWordItem w, _TableLayout layout) {
    final candidates = <(_NumericCol col, double anchorRight)>[
      if (layout.debitRightX != null) (_NumericCol.debit, layout.debitRightX!),
      if (layout.creditRightX != null) (_NumericCol.credit, layout.creditRightX!),
      if (layout.balanceRightX != null) (_NumericCol.balance, layout.balanceRightX!),
    ];
    if (candidates.isEmpty) return _NumericCol.debit;

    var best = candidates.first;
    var bestDist = (w.right - best.$2).abs();
    for (var i = 1; i < candidates.length; i++) {
      final dist = (w.right - candidates[i].$2).abs();
      if (dist < bestDist) {
        best = candidates[i];
        bestDist = dist;
      }
    }
    return best.$1;
  }
}

enum _NumericCol { debit, credit, balance }
