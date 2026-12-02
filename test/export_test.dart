import 'package:flutter_test/flutter_test.dart';
import 'package:pocket/core/dates.dart';
import 'package:pocket/core/export.dart';
import 'package:pocket/core/pdf_export.dart';
import 'package:pocket/data/models.dart';
import 'package:pocket/domain/trip_splitter.dart';
import 'package:pocket/state/ledger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CSV export generates correct headers and escapes commas', () {
    final ledger = Ledger(
      settings: const Settings(
        stipendPaise: 250000,
        cycleStartDay: 1,
        hideAmounts: false,
        onboarded: true,
      ),
      categories: const [
        Category(id: 'food', name: 'Food', icon: 'food', isSystem: true, sortOrder: 0),
        Category(id: 'snacks', name: 'Snacks', icon: 'snacks', isSystem: true, sortOrder: 1),
      ],
      transactions: [
        Txn(
          id: '1',
          amountPaise: 4500,
          direction: Direction.debit,
          occurredAtMs: DateTime(2026, 10, 28, 13, 30).millisecondsSinceEpoch,
          localDate: const LocalDate(2026, 10, 28),
          merchant: 'Canteen, North Block',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: 'Thali lunch',
        ),
        Txn(
          id: '2',
          amountPaise: 2000,
          direction: Direction.credit,
          occurredAtMs: DateTime(2026, 10, 28, 14, 0).millisecondsSinceEpoch,
          localDate: const LocalDate(2026, 10, 28),
          merchant: 'Rahul',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: 'Split share',
        ),
      ],
      outings: const [],
    );

    final csv = LedgerExport.toCsv(ledger);
    expect(csv.contains('Date,Time,Bucket,Category,Type,Title/Merchant,Note,Amount (Rupees),Outing'), isTrue);
    expect(csv.contains('2026-10-28'), isTrue);
    expect(csv.contains('"Canteen, North Block"'), isTrue);
    expect(csv.contains('Credit/Refund'), isTrue);
    expect(csv.contains('45.00'), isTrue);
    expect(csv.contains('20.00'), isTrue);
  });

  test('SummaryPdfExporter builds multi-page document with itemized transactions and reasons', () async {
    final today = LocalDate.today();
    final ledger = Ledger(
      settings: const Settings(
        stipendPaise: 3000000, // 30,000 Rs
        cycleStartDay: 1,
        hideAmounts: false,
        onboarded: true,
      ),
      categories: const [
        Category(id: 'food', name: 'Food & Dining', icon: 'food', isSystem: true, sortOrder: 0),
        Category(id: 'transit', name: 'Transit & Travel', icon: 'transit', isSystem: true, sortOrder: 1),
      ],
      outings: [
        Outing(
          id: 'outing-1',
          title: 'Campus Fest',
          localDate: today,
          note: 'Annual festival trip',
        ),
      ],
      transactions: [
        Txn(
          id: 't1',
          amountPaise: 15000, // 150 Rs
          direction: Direction.debit,
          occurredAtMs: DateTime.now().subtract(const Duration(hours: 4)).millisecondsSinceEpoch,
          localDate: today,
          merchant: 'Swiggy',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: 'Paneer Biryani lunch',
        ),
        Txn(
          id: 't2',
          amountPaise: 2500, // 25 Rs
          direction: Direction.debit,
          occurredAtMs: DateTime.now().subtract(const Duration(hours: 3)).millisecondsSinceEpoch,
          localDate: today,
          merchant: 'Tapri Chai',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: 'Masala chai & bun maska',
        ),
        Txn(
          id: 't3',
          amountPaise: 65000, // 650 Rs
          direction: Direction.debit,
          occurredAtMs: DateTime.now().subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
          localDate: today,
          merchant: 'Uber Auto',
          categoryId: 'transit',
          bucket: Bucket.outing,
          outingId: 'outing-1',
          note: 'Ride to stadium',
        ),
        Txn(
          id: 't4',
          amountPaise: 5000, // 50 Rs
          direction: Direction.credit,
          occurredAtMs: DateTime.now().subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
          localDate: today,
          merchant: 'Aman',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: 'Slice UPI · aman@upi',
        ),
      ],
    );

    final doc = await SummaryPdfExporter.buildPdf(ledger);
    final bytes = await doc.save();
    expect(bytes.isNotEmpty, isTrue);
    expect(doc.document.pdfPageList.pages.isNotEmpty, isTrue);

    final result = await SummaryPdfExporter.saveSummaryPdf(ledger);
    expect(result.filename.startsWith('Pocket_Statement_'), isTrue);
    expect(await result.file.exists(), isTrue);
  });

  test('Outing session exports dedicated PDF and Excel/CSV with only that outing', () async {
    final today = LocalDate.today();
    const outing1 = Outing(
      id: 'out-1',
      title: 'Coorg Road Trip',
      localDate: LocalDate(2026, 11, 15),
      note: 'Weekend getaway',
    );
    const outing2 = Outing(
      id: 'out-2',
      title: 'Movie Night',
      localDate: LocalDate(2026, 11, 20),
      note: '',
    );

    final out1Txns = [
      Txn(
        id: 'o1_t1',
        amountPaise: 120000,
        direction: Direction.debit,
        occurredAtMs: DateTime(2026, 11, 15, 9, 30).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 15),
        merchant: 'Zoomcar',
        categoryId: 'transit',
        bucket: Bucket.outing,
        outingId: 'out-1',
        note: 'Fuel split',
      ),
      Txn(
        id: 'o1_t2',
        amountPaise: 45000,
        direction: Direction.debit,
        occurredAtMs: DateTime(2026, 11, 15, 20, 0).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 15),
        merchant: 'Coorg Cafe',
        categoryId: 'food',
        bucket: Bucket.outing,
        outingId: 'out-1',
        note: 'Dinner',
      ),
    ];

    final otherTxns = [
      Txn(
        id: 'o2_t1',
        amountPaise: 30000,
        direction: Direction.debit,
        occurredAtMs: DateTime(2026, 11, 20, 19, 0).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 20),
        merchant: 'PVR',
        categoryId: 'misc',
        bucket: Bucket.outing,
        outingId: 'out-2',
        note: 'Tickets',
      ),
      Txn(
        id: 'd1',
        amountPaise: 8000,
        direction: Direction.debit,
        occurredAtMs: DateTime.now().millisecondsSinceEpoch,
        localDate: today,
        merchant: 'Mess',
        categoryId: 'food',
        bucket: Bucket.daily,
        note: 'Lunch',
      ),
    ];

    final ledger = Ledger(
      settings: const Settings(stipendPaise: 3000000, cycleStartDay: 1, hideAmounts: false, onboarded: true),
      categories: const [
        Category(id: 'food', name: 'Food', icon: 'food', isSystem: true, sortOrder: 0),
        Category(id: 'transit', name: 'Transit', icon: 'transit', isSystem: true, sortOrder: 1),
      ],
      transactions: [...out1Txns, ...otherTxns],
      outings: const [outing1, outing2],
    );

    // Outing-only CSV
    final outingCsv = LedgerExport.toOutingCsv(ledger, outing: outing1, txns: out1Txns);
    expect(outingCsv.contains('Zoomcar'), isTrue);
    expect(outingCsv.contains('Coorg Cafe'), isTrue);
    expect(outingCsv.contains('Coorg Road Trip'), isTrue);
    expect(outingCsv.contains('PVR'), isFalse);
    expect(outingCsv.contains('Mess'), isFalse);

    final csvResult = await LedgerExport.saveOutingCsv(ledger, outing: outing1, txns: out1Txns);
    expect(csvResult.filename, 'Pocket_Outing_Coorg_Road_Trip_2026-11-15.csv');
    expect(await csvResult.file.exists(), isTrue);

    // Outing-only PDF
    final pdfDoc = await SummaryPdfExporter.buildOutingPdf(ledger, outing: outing1, txns: out1Txns);
    expect((await pdfDoc.save()).isNotEmpty, isTrue);

    final pdfResult = await SummaryPdfExporter.saveOutingPdf(ledger, outing: outing1, txns: out1Txns);
    expect(pdfResult.filename, 'Pocket_Outing_Coorg_Road_Trip_2026-11-15.pdf');
    expect(await pdfResult.file.exists(), isTrue);
  });

  test('Previous month cycle selection exports target cycle PDF and CSV accurately', () async {
    const decDate = LocalDate(2026, 12, 2);
    const novDate = LocalDate(2026, 11, 14);
    const octDate = LocalDate(2026, 10, 10);

    final ledger = Ledger(
      settings: const Settings(stipendPaise: 2000000, cycleStartDay: 1, hideAmounts: false, onboarded: true),
      categories: const [
        Category(id: 'food', name: 'Food', icon: 'food', isSystem: true, sortOrder: 0),
      ],
      transactions: [
        Txn(
          id: 'oct1',
          amountPaise: 10000,
          direction: Direction.debit,
          occurredAtMs: DateTime(2026, 10, 10, 12, 0).millisecondsSinceEpoch,
          localDate: octDate,
          merchant: 'Oct Cafe',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: '',
        ),
        Txn(
          id: 'nov1',
          amountPaise: 25000,
          direction: Direction.debit,
          occurredAtMs: DateTime(2026, 11, 14, 13, 0).millisecondsSinceEpoch,
          localDate: novDate,
          merchant: 'Nov Biryani',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: 'Treat',
        ),
        Txn(
          id: 'dec1',
          amountPaise: 5000,
          direction: Direction.debit,
          occurredAtMs: DateTime(2026, 12, 2, 10, 0).millisecondsSinceEpoch,
          localDate: decDate,
          merchant: 'Dec Chai',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: '',
        ),
      ],
      outings: const [],
    );

    final cycles = availableCycles(ledger, anchorToday: decDate);
    expect(cycles.length, 3); // Dec, Nov, Oct
    expect(cycles[0].start, const LocalDate(2026, 12, 1));
    expect(cycles[1].start, const LocalDate(2026, 11, 1));
    expect(cycles[2].start, const LocalDate(2026, 10, 1));

    final novCycle = cycles[1];
    final novCsv = LedgerExport.toCycleCsv(ledger, novCycle);
    expect(novCsv.contains('Nov Biryani'), isTrue);
    expect(novCsv.contains('Dec Chai'), isFalse);
    expect(novCsv.contains('Oct Cafe'), isFalse);

    final novPdf = await SummaryPdfExporter.saveSummaryPdf(ledger, targetCycle: novCycle);
    expect(novPdf.filename, 'Pocket_Statement_2026-11-01.pdf');
    expect(await novPdf.file.exists(), isTrue);
  });

  test('FriendPassbook computes Debit/Credit/Running Balance and generates PDF & CSV', () async {
    final splits = [
      FriendSplit(
        id: 's1',
        friendName: 'Easwardev',
        amountPaise: 11900,
        direction: SplitDirection.youOwe,
        occurredAtMs: DateTime(2026, 11, 24, 14, 29).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 24),
        note: 'Ghee roast + lime juice',
      ),
      FriendSplit(
        id: 's2',
        friendName: 'Easwardev',
        amountPaise: 1300,
        direction: SplitDirection.youAreOwed,
        occurredAtMs: DateTime(2026, 11, 24, 14, 50).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 24),
        note: 'gowri shankar to railway station',
      ),
      FriendSplit(
        id: 's3',
        friendName: 'Easwardev',
        amountPaise: 20000,
        direction: SplitDirection.youAreOwed,
        occurredAtMs: DateTime(2026, 11, 25, 23, 59).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 25),
        note: 'scooter',
      ),
      FriendSplit(
        id: 's4',
        friendName: 'Easwardev',
        amountPaise: 1200,
        direction: SplitDirection.youOwe,
        occurredAtMs: DateTime(2026, 11, 29, 10, 47).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 29),
        note: 'lighthouse',
      ),
      FriendSplit(
        id: 's5',
        friendName: 'Easwardev',
        amountPaise: 16100,
        direction: SplitDirection.youOwe,
        occurredAtMs: DateTime(2026, 11, 29, 10, 48).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 29),
        note: 'petrol',
      ),
      FriendSplit(
        id: 's6',
        friendName: 'Easwardev',
        amountPaise: 13500,
        direction: SplitDirection.youOwe,
        occurredAtMs: DateTime(2026, 11, 29, 12, 0).millisecondsSinceEpoch,
        localDate: const LocalDate(2026, 11, 29),
        note: 'lunch',
      ),
    ];

    final passbook = FriendPassbook.fromSplits(friendName: 'Easwardev', splits: splits);
    expect(passbook.totalCreditPaise, 21300);
    expect(passbook.totalDebitPaise, 42700);
    expect(passbook.netBalancePaise, -21400);
    expect(passbook.entries[0].runningBalancePaise, -11900);
    expect(passbook.entries[1].runningBalancePaise, -10600);
    expect(passbook.entries[2].runningBalancePaise, 9400);
    expect(passbook.entries[3].runningBalancePaise, 8200);
    expect(passbook.entries[4].runningBalancePaise, -7900);
    expect(passbook.entries[5].runningBalancePaise, -21400);

    final csv = LedgerExport.toFriendLedgerCsv(passbook);
    expect(csv.contains('Debit (You Owe),Credit (They Owe You),Running Balance'), isTrue);
    expect(csv.contains('Ghee roast + lime juice'), isTrue);
    expect(csv.contains('-214.00'), isTrue);

    final pdfRes = await SummaryPdfExporter.saveFriendLedgerPdf(passbook);
    expect(pdfRes.filename, 'Pocket_Statement_Easwardev_2026-11-29.pdf');
    expect(await pdfRes.file.exists(), isTrue);
  });

  test('TripSplitEngine calculates Who Owes Whom settlements and generates PDF/CSV', () async {
    final expenses = [
      TripExpense(
        id: 'e1',
        title: 'Petrol',
        paidBy: 'Easwardev',
        amountPaise: 60000, // 600 Rs
        splitAmong: const ['You', 'Easwardev', 'Rahul'],
        occurredAtMs: DateTime(2026, 11, 29, 10, 0).millisecondsSinceEpoch,
      ),
      TripExpense(
        id: 'e2',
        title: 'Dinner',
        paidBy: 'You',
        amountPaise: 90000, // 900 Rs
        splitAmong: const ['You', 'Easwardev', 'Rahul'],
        occurredAtMs: DateTime(2026, 11, 29, 21, 0).millisecondsSinceEpoch,
      ),
    ];

    final summary = TripSplitEngine.settle(
      participants: const ['You', 'Easwardev', 'Rahul'],
      expenses: expenses,
    );

    expect(summary.totalExpensePaise, 150000);
    final byPerson = {for (final b in summary.balances) b.name: b};
    // Total 1500 / 3 = 500 each -> You +400, Easwardev +100, Rahul -500
    expect(byPerson['You']!.netPaise, 40000);
    expect(byPerson['Easwardev']!.netPaise, 10000);
    expect(byPerson['Rahul']!.netPaise, -50000);

    expect(summary.transfers.length, 2);
    expect(summary.transfers[0].from, 'Rahul');
    expect(summary.transfers[0].to, 'You');
    expect(summary.transfers[0].amountPaise, 40000);
    expect(summary.transfers[1].from, 'Rahul');
    expect(summary.transfers[1].to, 'Easwardev');
    expect(summary.transfers[1].amountPaise, 10000);

    final pdfRes = await SummaryPdfExporter.saveTripSettlementPdf(
      tripName: 'Coorg Trip',
      expenses: expenses,
      summary: summary,
    );
    expect(pdfRes.filename.startsWith('Pocket_Trip_Split_Coorg_Trip_'), isTrue);
    expect(await pdfRes.file.exists(), isTrue);
  });
}

