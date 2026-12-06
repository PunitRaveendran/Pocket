import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket/core/bank_statement_pdf_parser.dart';
import 'package:pocket/core/dates.dart';
import 'package:pocket/core/pdf_statement_service.dart';
import 'package:pocket/data/database.dart';
import 'package:pocket/data/repository.dart';
import 'package:pocket/state/ledger.dart';
import 'package:pocket/theme/app_theme.dart';
import 'package:pocket/theme/tokens.dart';
import 'package:pocket/ui/sheets/database_explorer_sheet.dart';
import 'package:pocket/ui/sheets/pdf_statement_import_sheet.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

List<PdfWordItem> _buildSbiMockWords() {
  final words = <PdfWordItem>[];

  void addRowTokens(double top, List<(double left, double right, String text)> tokens) {
    for (final tok in tokens) {
      final parts = tok.$3.split(' ');
      if (parts.length == 1) {
        words.add(
          PdfWordItem(
            pageIndex: 0,
            text: tok.$3,
            left: tok.$1,
            top: top,
            right: tok.$2,
            bottom: top + 10,
          ),
        );
      } else {
        final totalWidth = tok.$2 - tok.$1;
        final totalChars = tok.$3.length;
        var curLeft = tok.$1;
        for (var i = 0; i < parts.length; i++) {
          final p = parts[i];
          if (p.isEmpty) continue;
          final w = totalWidth * (p.length / totalChars);
          words.add(
            PdfWordItem(
              pageIndex: 0,
              text: p,
              left: curLeft,
              top: top,
              right: curLeft + w,
              bottom: top + 10,
              trailingSpace: i < parts.length - 1 || tok.$3.endsWith(' '),
            ),
          );
          curLeft += w + (totalWidth / totalChars);
        }
      }
    }
  }

  // Account header metadata above table
  addRowTokens(40, [
    (36, 120, 'Account Name'),
    (160, 260, ': Mr. MODI RUDRA'),
  ]);
  addRowTokens(140, [
    (36, 150, 'Balance as on 4 Nov 2026'),
    (160, 220, ': 16,902.73'),
  ]);
  addRowTokens(170, [
    (36, 260, 'Account Statement from 4 Nov 2026 to 30 Nov 2026'),
  ]);

  // Table header
  addRowTokens(200, [
    (36, 80, 'Txn Date'),
    (86, 132, 'Value Date'),
    (138, 198, 'Description'),
    (292, 355, 'Ref No./Cheque'),
    (385, 415, 'Debit'),
    (460, 495, 'Credit'),
    (540, 585, 'Balance'),
  ]);

  // Row 1: 6 Nov 2026 | AIRTEL P | 529.82 | 16,372.91
  addRowTokens(220, [
    (36, 80, '6 Nov 2026'),
    (86, 130, '6 Nov 2026'),
    (138, 200, 'TO TRANSFER-'),
    (382, 415, '529.82'),
    (540, 585, '16,372.91'),
  ]);
  addRowTokens(230, [(138, 276, 'UPI/DR/667619478759/AIRTEL ')]);
  addRowTokens(240, [(138, 262, 'P/UTIB/airtelpaym/Airte-')]);

  // Row 2: 6 Nov 2026 | LEELA K | 20.00 | 16,352.91
  addRowTokens(258, [
    (36, 80, '6 Nov 2026'),
    (86, 130, '6 Nov 2026'),
    (138, 200, 'TO TRANSFER-'),
    (388, 415, '20.00'),
    (540, 585, '16,352.91'),
  ]);
  addRowTokens(268, [(138, 275, 'UPI/DR/631093727539/LEELA ')]);
  addRowTokens(278, [(138, 266, 'K /CIUB/eze0331378/dairy-')]);

  // Row 3: 6 Nov 2026 | PAVITHRA (wrapped mid-word PAVITH + RA) | Credit 10.00 | 16,362.91
  addRowTokens(296, [
    (36, 80, '6 Nov 2026'),
    (86, 130, '6 Nov 2026'),
    (138, 200, 'BY TRANSFER-'),
    (468, 495, '10.00'),
    (540, 585, '16,362.91'),
  ]);
  addRowTokens(306, [(138, 285, 'UPI/CR/631010767649/PAVITH')]);
  addRowTokens(316, [(138, 268, 'RA/FDRL/pavithra.m/UPI-')]);

  // Row 4: 7 Nov 2026 | SHIJU KU | 16.00 | 16,346.91
  addRowTokens(334, [
    (36, 80, '7 Nov 2026'),
    (86, 130, '7 Nov 2026'),
    (138, 200, 'TO TRANSFER-'),
    (388, 415, '16.00'),
    (540, 585, '16,346.91'),
  ]);
  addRowTokens(344, [(138, 275, 'UPI/DR/667782991797/SHIJU ')]);
  addRowTokens(354, [(138, 272, 'KU/UTIB/gpay-12199/eggs-')]);

  // Row 5: 8 Nov 2026 | A PUNIT | 76.00 | 16,270.91
  addRowTokens(372, [
    (36, 80, '8 Nov 2026'),
    (86, 130, '8 Nov 2026'),
    (138, 200, 'TO TRANSFER-'),
    (388, 415, '76.00'),
    (540, 585, '16,270.91'),
  ]);
  addRowTokens(382, [(138, 255, 'UPI/DR/631297962668/A')]);
  addRowTokens(392, [(138, 280, 'PUNIT/HDFC/punitravee/kombu-')]);

  // Row 6: 8 Nov 2026 | Karthika (wrapped Karthik + a) | 146.00 | 16,124.91
  addRowTokens(410, [
    (36, 80, '8 Nov 2026'),
    (86, 130, '8 Nov 2026'),
    (138, 200, 'TO TRANSFER-'),
    (382, 415, '146.00'),
    (540, 585, '16,124.91'),
  ]);
  addRowTokens(420, [(138, 286, 'UPI/DR/631216825759/Karthik')]);
  addRowTokens(430, [(138, 274, 'a/YESB/q327326609/eveni-')]);

  // Row 7: 8 Nov 2026 | PARTHSA | Credit 45.00 | 16,169.91
  addRowTokens(448, [
    (36, 80, '8 Nov 2026'),
    (86, 130, '8 Nov 2026'),
    (138, 200, 'BY TRANSFER-'),
    (468, 495, '45.00'),
    (540, 585, '16,169.91'),
  ]);
  addRowTokens(458, [(138, 284, 'UPI/CR/631216838737/PARTH')]);
  addRowTokens(468, [(138, 274, 'SA/SBIN/bajadparth/chips-')]);

  // Row 8: 8 Nov 2026 | SNEH NIP | Credit 55.00 | 16,224.91
  addRowTokens(486, [
    (36, 80, '8 Nov 2026'),
    (86, 130, '8 Nov 2026'),
    (138, 200, 'BY TRANSFER-'),
    (468, 495, '55.00'),
    (540, 585, '16,224.91'),
  ]);
  addRowTokens(496, [(138, 268, 'UPI/CR/111130821358/SNEH')]);
  addRowTokens(506, [(138, 274, 'NIP/ICIC/8347350934/UPI P-')]);

  // Row 9: 9 Nov 2026 | SNEH NIP | 20.00 | 16,204.91
  addRowTokens(524, [
    (36, 80, '9 Nov 2026'),
    (86, 130, '9 Nov 2026'),
    (138, 200, 'TO TRANSFER-'),
    (388, 415, '20.00'),
    (540, 585, '16,204.91'),
  ]);
  addRowTokens(534, [(138, 268, 'UPI/DR/631365352283/SNEH')]);
  addRowTokens(544, [(138, 274, 'NIP/ICIC/8347350934/samos-')]);

  // Row 10: 9 Nov 2026 | RISHABH K (wrapped RISHA + BH K) | 10.00 | 16,194.91
  addRowTokens(562, [
    (36, 80, '9 Nov 2026'),
    (86, 130, '9 Nov 2026'),
    (138, 200, 'TO TRANSFER-'),
    (388, 415, '10.00'),
    (540, 585, '16,194.91'),
  ]);
  addRowTokens(572, [(138, 285, 'UPI/DR/631380524269/RISHA')]);
  addRowTokens(582, [(138, 274, 'BH K/HDFC/rishabh06u/katt-')]);

  // Row 11: Wrapped date "11 Nov" + "2026" | LEELA K | 10.00 | 16,184.91
  addRowTokens(600, [
    (45, 78, '11 Nov'),
    (95, 128, '11 Nov'),
    (138, 200, 'TO TRANSFER-'),
    (388, 415, '10.00'),
    (540, 585, '16,184.91'),
  ]);
  addRowTokens(610, [
    (52, 76, '2026'),
    (100, 126, '2026'),
    (138, 275, 'UPI/DR/631541843664/LEELA '),
  ]);
  addRowTokens(620, [(138, 274, 'K /CIUB/eze0331378/munch-')]);

  // Row 12: Wrapped date "11 Nov" + "2026" | PAVITHRA | 20.00 | 16,164.91
  addRowTokens(638, [
    (45, 78, '11 Nov'),
    (95, 128, '11 Nov'),
    (138, 200, 'TO TRANSFER-'),
    (388, 415, '20.00'),
    (540, 585, '16,164.91'),
  ]);
  addRowTokens(648, [
    (52, 76, '2026'),
    (100, 126, '2026'),
    (138, 285, 'UPI/DR/631549035635/PAVITH'),
  ]);
  addRowTokens(658, [(138, 274, 'RA/FDRL/pavithra.m/lemon-')]);

  return words;
}

Future<Uint8List> _createEncryptedSbiSamplePdf({required String password}) async {
  final doc = sf.PdfDocument();
  final page = doc.pages.add();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 9);
  final brush = sf.PdfSolidBrush(sf.PdfColor(0, 0, 0));

  void draw(double x, double y, String text, {double width = 170}) {
    page.graphics.drawString(
      text,
      font,
      brush: brush,
      bounds: Rect.fromLTWH(x, y, width, 45),
    );
  }

  draw(30, 30, 'Account Statement from 4 Nov 2026 to 30 Nov 2026', width: 320);
  draw(30, 48, 'Balance as on 4 Nov 2026 : 16,902.73', width: 320);

  draw(30, 75, 'Txn Date', width: 60);
  draw(95, 75, 'Value Date', width: 60);
  draw(160, 75, 'Description', width: 170);
  draw(340, 75, 'Ref No.', width: 50);
  draw(395, 75, 'Debit', width: 50);
  draw(450, 75, 'Credit', width: 50);
  draw(510, 75, 'Balance', width: 70);

  draw(30, 100, '6 Nov 2026', width: 60);
  draw(95, 100, '6 Nov 2026', width: 60);
  draw(160, 100, 'TO TRANSFER-\nUPI/DR/631093727539/LEELA \nK /CIUB/eze0331378/dairy-', width: 175);
  draw(395, 100, '20.00', width: 50);
  draw(510, 100, '16,882.73', width: 70);

  draw(30, 140, '8 Nov 2026', width: 60);
  draw(95, 140, '8 Nov 2026', width: 60);
  draw(160, 140, 'TO TRANSFER-\nUPI/DR/631297962668/A\nPUNIT/HDFC/punit/kombu-', width: 175);
  draw(395, 140, '76.00', width: 50);
  draw(510, 140, '16,806.73', width: 70);

  draw(30, 180, '8 Nov 2026', width: 60);
  draw(95, 180, '8 Nov 2026', width: 60);
  draw(160, 180, 'BY TRANSFER-\nUPI/CR/631216838737/PARTH\nSA/SBIN/parth/chips-', width: 175);
  draw(450, 180, '45.00', width: 50);
  draw(510, 180, '16,851.73', width: 70);

  doc.security.algorithm = sf.PdfEncryptionAlgorithm.aesx128Bit;
  doc.security.userPassword = password;

  final bytes = await doc.save();
  doc.dispose();
  return Uint8List.fromList(bytes);
}

void main() {
  group('BankStatementPdfParser Coordinate & SBI Format Tests', () {
    test('Parses all 12 SBI statement rows with wrapped names, wrapped dates, debits, and credits', () {
      final result = BankStatementPdfParser.parseWords(_buildSbiMockWords());

      expect(result.status, PdfStatementLoadStatus.success);
      expect(result.openingBalancePaise, 1690273);
      expect(result.transactions.length, 12);
      expect(result.debits.length, 9);
      expect(result.credits.length, 3);

      // Row 1: Airtel P - 529.82 on 6 Nov 2026
      final r0 = result.transactions[0];
      expect(r0.localDate, const LocalDate(2026, 11, 6));
      expect(r0.isDebit, isTrue);
      expect(r0.amountPaise, 52982);
      expect(r0.merchant, 'Airtel P');
      expect(r0.referenceId, '667619478759');

      // Row 2: Leela K - 20.00 (dairy -> food)
      final r1 = result.transactions[1];
      expect(r1.localDate, const LocalDate(2026, 11, 6));
      expect(r1.isDebit, isTrue);
      expect(r1.amountPaise, 2000);
      expect(r1.merchant, 'Leela K');
      expect(r1.note, 'dairy');
      expect(r1.suggestedCategoryId, 'food');

      // Row 3: Pavithra credit +10.00 (wrapped PAVITH + RA)
      final r2 = result.transactions[2];
      expect(r2.isDebit, isFalse);
      expect(r2.amountPaise, 1000);
      expect(r2.merchant, 'Pavithra');
      expect(r2.note, 'Bank Statement');

      // Row 4: Shiju Ku - 16.00 (eggs -> food)
      final r3 = result.transactions[3];
      expect(r3.localDate, const LocalDate(2026, 11, 7));
      expect(r3.merchant, 'Shiju Ku');
      expect(r3.note, 'eggs');
      expect(r3.suggestedCategoryId, 'food');

      // Row 5: A Punit - 76.00 on 8 Nov 2026
      final r4 = result.transactions[4];
      expect(r4.localDate, const LocalDate(2026, 11, 8));
      expect(r4.merchant, 'A Punit');
      expect(r4.note, 'kombu');

      // Row 6: Karthika (wrapped Karthik + a) - 146.00
      final r5 = result.transactions[5];
      expect(r5.merchant, 'Karthika');
      expect(r5.amountPaise, 14600);
      expect(r5.note, 'eveni');

      // Row 7: Parthsa credit +45.00
      final r6 = result.transactions[6];
      expect(r6.isDebit, isFalse);
      expect(r6.merchant, 'Parthsa');
      expect(r6.amountPaise, 4500);

      // Row 8: Sneh Nip credit +55.00
      final r7 = result.transactions[7];
      expect(r7.isDebit, isFalse);
      expect(r7.merchant, 'Sneh Nip');
      expect(r7.amountPaise, 5500);

      // Row 9: Sneh Nip debit 20.00 (samos -> snacks) on 9 Nov 2026
      final r8 = result.transactions[8];
      expect(r8.localDate, const LocalDate(2026, 11, 9));
      expect(r8.isDebit, isTrue);
      expect(r8.merchant, 'Sneh Nip');
      expect(r8.suggestedCategoryId, 'snacks');

      // Row 10: Rishabh K (wrapped RISHA + BH K) - 10.00
      final r9 = result.transactions[9];
      expect(r9.localDate, const LocalDate(2026, 11, 9));
      expect(r9.merchant, 'Rishabh K');
      expect(r9.amountPaise, 1000);

      // Row 11 & 12: Wrapped dates "11 Nov" + "2026"
      final r10 = result.transactions[10];
      expect(r10.localDate, const LocalDate(2026, 11, 11));
      expect(r10.merchant, 'Leela K');
      expect(r10.note, 'munch');
      expect(r10.suggestedCategoryId, 'snacks');

      final r11 = result.transactions[11];
      expect(r11.localDate, const LocalDate(2026, 11, 11));
      expect(r11.merchant, 'Pavithra');
      expect(r11.note, 'lemon');
      expect(r11.suggestedCategoryId, 'snacks');
    });

    test('Decrypts real password-protected PDF, detects missing/wrong password, and parses rows', () async {
      final pdfBytes = await _createEncryptedSbiSamplePdf(password: 'MODI1234');

      // 1. Without password -> passwordRequired
      final noPwdRes = BankStatementPdfParser.loadAndParse(pdfBytes);
      expect(noPwdRes.status, PdfStatementLoadStatus.passwordRequired);

      // 2. Wrong password -> invalidPassword
      final badPwdRes = BankStatementPdfParser.loadAndParse(pdfBytes, password: 'WRONG');
      expect(badPwdRes.status, PdfStatementLoadStatus.invalidPassword);

      // 3. Correct password -> success with parsed rows
      final okRes = BankStatementPdfParser.loadAndParse(pdfBytes, password: 'MODI1234');
      expect(okRes.status, PdfStatementLoadStatus.success);
      expect(okRes.transactions.length, 3);
      expect(okRes.transactions[0].merchant, 'Leela K');
      expect(okRes.transactions[0].amountPaise, 2000);
      expect(okRes.transactions[0].localDate, const LocalDate(2026, 11, 6));
      expect(okRes.transactions[1].merchant, 'A Punit');
      expect(okRes.transactions[1].amountPaise, 7600);
      expect(okRes.transactions[1].localDate, const LocalDate(2026, 11, 8));
      expect(okRes.transactions[2].isDebit, isFalse);
      expect(okRes.transactions[2].merchant, 'Parthsa');
      expect(okRes.transactions[2].amountPaise, 4500);
    });
  });

  group('Direct Repository Import & Deduplication Tests', () {
    test('Imports spends directly into transactions on exact dates, bypassing pending inbox', () async {
      final repo = PocketRepository(PocketDatabase.instance, inMemory: true);
      await repo.wipe();
      await repo.saveMerchantAlias('Aliased Shop Raw', 'Campus Store');

      final parsed = BankStatementPdfParser.parseWords(_buildSbiMockWords());
      final customAliased = PdfStatementTxn(
        amountPaise: 5000,
        isDebit: true,
        localDate: const LocalDate(2026, 11, 10),
        occurredAt: DateTime(2026, 11, 10, 12, 0),
        merchant: 'Aliased Shop Raw',
        note: 'stationery',
        suggestedCategoryId: 'study',
        rawDescription: 'TO TRANSFER-UPI/DR/999999999999/ALIASED SHOP RAW',
        fingerprint: 'utr:999999999999:d:5000',
      );

      final summary = await repo.importBankStatementTransactions(
        [...parsed.transactions, customAliased],
        includeCredits: false,
      );

      expect(summary.importedCount, 10);
      expect(summary.skippedDuplicateCount, 0);

      final ledger = await repo.load();
      // Pending inbox remains completely empty (Recent Transactions not touched)
      expect(ledger.pendingInbox, isEmpty);
      expect(ledger.transactions.length, 10);

      // Verify exact dates & occurredAt alignment + learned merchant alias
      final punitTxn = ledger.transactions.firstWhere((t) => t.merchant == 'A Punit');
      expect(punitTxn.localDate, const LocalDate(2026, 11, 8));
      expect(LocalDate.fromDateTime(punitTxn.occurredAt), const LocalDate(2026, 11, 8));
      expect(punitTxn.amountPaise, 7600);

      final aliasedTxn = ledger.transactions.firstWhere((t) => t.merchant == 'Campus Store');
      expect(aliasedTxn.localDate, const LocalDate(2026, 11, 10));
      expect(aliasedTxn.categoryId, 'study');

      // Re-importing the exact same statement skips duplicates cleanly
      final secondImport = await repo.importBankStatementTransactions(
        [...parsed.transactions, customAliased],
        includeCredits: false,
      );
      expect(secondImport.importedCount, 0);
      expect(secondImport.skippedDuplicateCount, 10);
    });
  });

  group('PdfStatementImportSheet Password Prompt Widget Tests', () {
    testWidgets('Prompts for password, handles wrong password, unlocks, and adds spends directly', (tester) async {
      final repo = PocketRepository(PocketDatabase.instance, inMemory: true);
      await repo.wipe();
      final pdfBytes = await _createEncryptedSbiSamplePdf(password: 'SECRET99');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            pdfStatementServiceProvider.overrideWithValue(const PdfStatementService()),
          ],
          child: TokenScope(
            tokens: PaperTokens.light,
            child: MaterialApp(
              theme: PocketTheme.of(Brightness.light),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => showPdfStatementImportSheet(
                      ctx,
                      initialFile: PickedPdfFile(
                        filename: 'sbi_nov_2026.pdf',
                        bytes: pdfBytes,
                      ),
                    ),
                    child: const Text('Open Import'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Import'));
      await tester.pumpAndSettle();

      // Should automatically prompt for password
      expect(find.text('Password Protected PDF'), findsOneWidget);
      expect(find.text('Unlock & Read'), findsOneWidget);

      // Enter wrong password
      await tester.enterText(find.byType(TextField), 'BADPASS');
      await tester.tap(find.text('Unlock & Read'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect PDF password'), findsOneWidget);

      // Enter right password
      await tester.enterText(find.byType(TextField), 'SECRET99');
      await tester.tap(find.text('Unlock & Read'));
      await tester.pumpAndSettle();

      // Preview screen shown with 2 spends and 1 credit (all 3 checked by default)
      expect(find.text('2 spends · 1 credit'), findsOneWidget);
      expect(find.text('Leela K'), findsOneWidget);
      expect(find.text('A Punit'), findsOneWidget);
      expect(find.text('Parthsa'), findsOneWidget);
      expect(find.text('Add 3 Transactions'), findsOneWidget);

      await tester.tap(find.text('Add 3 Transactions'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));

      final ledger = await repo.load();
      expect(ledger.pendingInbox, isEmpty);
      expect(ledger.transactions.length, 3);
      expect(
        ledger.transactions.map((t) => (t.merchant, t.localDate)),
        containsAll([
          ('Leela K', const LocalDate(2026, 11, 6)),
          ('A Punit', const LocalDate(2026, 11, 8)),
          ('Parthsa', const LocalDate(2026, 11, 8)),
        ]),
      );
    });

    test(
      'softDeleteTxn clears PDF dedup marker for re-import and clearPdfImportedTransactions resets markers',
      () async {
        final repo = PocketRepository(PocketDatabase.instance, inMemory: true);
        await repo.wipe();

        final txns = [
          PdfStatementTxn(
            localDate: const LocalDate(2026, 11, 6),
            occurredAt: DateTime(2026, 11, 6, 12, 0),
            amountPaise: 5000,
            isDebit: true,
            merchant: 'Leela K',
            note: 'bank statement',
            suggestedCategoryId: 'other',
            rawDescription: 'TO TRANSFER-UPI/DR/631090339954/Leela K/YESB',
            referenceId: '631090339954',
            fingerprint: 'del_fp_1',
          ),
          PdfStatementTxn(
            localDate: const LocalDate(2026, 11, 8),
            occurredAt: DateTime(2026, 11, 8, 12, 0),
            amountPaise: 12000,
            isDebit: false,
            merchant: 'A Punit',
            note: 'bank statement',
            suggestedCategoryId: 'other',
            rawDescription: 'BY TRANSFER-UPI/CR/631206247221/A Punit/YESB',
            referenceId: '631206247221',
            fingerprint: 'del_fp_2',
          ),
        ];

        final first = await repo.importBankStatementTransactions(txns);
        expect(first.importedCount, 2);

        final second = await repo.importBankStatementTransactions(txns);
        expect(second.importedCount, 0);
        expect(second.skippedDuplicateCount, 2);

        // Soft-delete the first imported txn -> its PDF dedup marker must also clear.
        final deletedId = first.importedTxns.first.id;
        await repo.softDeleteTxn(deletedId);

        final afterDeleteLedger = await repo.load();
        expect(afterDeleteLedger.transactions.length, 1);

        // Re-importing the exact same statement now restores only the deleted row.
        final reimport = await repo.importBankStatementTransactions(txns);
        expect(reimport.importedCount, 1);
        expect(reimport.skippedDuplicateCount, 1);

        final summaryBeforeClear = await repo.getDatabaseTableSummary();
        expect(summaryBeforeClear['Transactions (active)'], 2);
        expect(summaryBeforeClear['PDF import markers'], 2);

        final clearedCount = await repo.clearPdfImportedTransactions();
        expect(clearedCount, 2);

        final afterClearLedger = await repo.load();
        expect(afterClearLedger.transactions, isEmpty);
        final summaryAfterClear = await repo.getDatabaseTableSummary();
        expect(summaryAfterClear['Transactions (active)'], 0);
        expect(summaryAfterClear['PDF import markers'], 0);
      },
    );

    testWidgets(
      'DatabaseExplorerSheet shows imported items, tables summary, and deletes single row',
      (tester) async {
        final repo = PocketRepository(PocketDatabase.instance, inMemory: true);
        await repo.wipe();

        await repo.importBankStatementTransactions([
          PdfStatementTxn(
            localDate: const LocalDate(2026, 11, 6),
            occurredAt: DateTime(2026, 11, 6, 12, 0),
            amountPaise: 5000,
            isDebit: true,
            merchant: 'Leela K',
            note: 'bank statement',
            suggestedCategoryId: 'other',
            rawDescription: 'TO TRANSFER-UPI/DR/631090339954/Leela K/YESB',
            referenceId: '631090339954',
            fingerprint: 'exp_fp_1',
          ),
          PdfStatementTxn(
            localDate: const LocalDate(2026, 11, 8),
            occurredAt: DateTime(2026, 11, 8, 12, 0),
            amountPaise: 12000,
            isDebit: false,
            merchant: 'A Punit',
            note: 'bank statement',
            suggestedCategoryId: 'other',
            rawDescription: 'BY TRANSFER-UPI/CR/631206247221/A Punit/YESB',
            referenceId: '631206247221',
            fingerprint: 'exp_fp_2',
          ),
        ]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              repositoryProvider.overrideWithValue(repo),
            ],
            child: TokenScope(
              tokens: PaperTokens.light,
              child: MaterialApp(
                theme: PocketTheme.of(Brightness.light),
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => Center(
                      child: ElevatedButton(
                        onPressed: () => showDatabaseExplorerSheet(ctx),
                        child: const Text('Open DB'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open DB'));
        await tester.pumpAndSettle();

        expect(find.text('Local Database'), findsOneWidget);
        expect(find.text('Leela K'), findsOneWidget);
        expect(find.text('A Punit'), findsOneWidget);
        expect(find.text('PDF'), findsNWidgets(2));

        // Delete the first visible transaction
        await tester.tap(find.byTooltip('Delete transaction').first);
        await tester.pumpAndSettle();

        final afterDelete = await repo.load();
        expect(afterDelete.transactions.length, 1);

        // Switch to Tables tab and verify SQLite summary renders
        await tester.tap(find.textContaining('Tables ('));
        await tester.pumpAndSettle();

        expect(find.text('SQLite Database Summary (pocket.db)'), findsOneWidget);
        expect(find.text('PDF import markers'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Clear All PDF Imports & Reset Markers'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Clear All PDF Imports & Reset Markers'), findsOneWidget);
      },
    );
  });
}
