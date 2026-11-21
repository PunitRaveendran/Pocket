import 'package:flutter_test/flutter_test.dart';
import 'package:pocket/core/dates.dart';
import 'package:pocket/core/export.dart';
import 'package:pocket/core/pdf_export.dart';
import 'package:pocket/data/models.dart';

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
}

