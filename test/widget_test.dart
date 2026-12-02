import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket/core/dates.dart';
import 'package:pocket/core/money.dart';
import 'package:pocket/data/models.dart';
import 'package:pocket/l10n/copy.dart';
import 'package:pocket/state/ledger.dart';
import 'package:pocket/theme/app_theme.dart';
import 'package:pocket/theme/tokens.dart';
import 'package:pocket/ui/insights/insights_screen.dart';
import 'package:pocket/ui/outings/outings_screen.dart';
import 'package:pocket/ui/shell.dart';
import 'package:pocket/ui/splits/splits_screen.dart';
import 'package:pocket/ui/today/today_screen.dart';
import 'package:pocket/ui/widgets/allowance_meter.dart';
import 'package:pocket/ui/widgets/amount_pad.dart';
import 'package:pocket/ui/widgets/lock_screen.dart';

Widget _wrap(Widget child, {Ledger? ledger}) {
  final sampleLedger = ledger ??
      Ledger(
        settings: const Settings(
          stipendPaise: 250000,
          cycleStartDay: 1,
          hideAmounts: false,
          onboarded: true,
        ),
        categories: const [
          Category(id: 'food', name: 'Food', icon: 'food', isSystem: true, sortOrder: 0),
          Category(id: 'snacks', name: 'Snacks', icon: 'snacks', isSystem: true, sortOrder: 1),
          Category(id: 'study', name: 'Study', icon: 'study', isSystem: true, sortOrder: 2),
          Category(id: 'misc', name: 'Misc', icon: 'misc', isSystem: true, sortOrder: 3),
        ],
        transactions: [
          Txn(
            id: 't1',
            amountPaise: 4000,
            direction: Direction.debit,
            occurredAtMs: DateTime.now().millisecondsSinceEpoch,
            localDate: LocalDate.today(),
            merchant: 'Canteen Thali',
            categoryId: 'food',
            bucket: Bucket.daily,
            note: 'Lunch',
          ),
          Txn(
            id: 't2',
            amountPaise: 1500,
            direction: Direction.debit,
            occurredAtMs: DateTime.now().millisecondsSinceEpoch,
            localDate: LocalDate.today(),
            merchant: 'Chai & Samosa',
            categoryId: 'snacks',
            bucket: Bucket.daily,
            note: 'Evening snack',
          ),
          Txn(
            id: 't3',
            amountPaise: 45000,
            direction: Direction.debit,
            occurredAtMs: DateTime.now().millisecondsSinceEpoch,
            localDate: LocalDate.today(),
            merchant: 'Trek Bus Fare',
            categoryId: 'misc',
            bucket: Bucket.outing,
            outingId: 'o1',
            note: 'Bus booking',
          ),
        ],
        outings: [
          Outing(
            id: 'o1',
            title: 'Nandi Hills Trek',
            localDate: LocalDate.today(),
            note: 'Weekend with batchmates',
          ),
        ],
        friendSplits: [
          FriendSplit(
            id: 's1',
            friendName: 'Rahul',
            amountPaise: 12000,
            direction: SplitDirection.youAreOwed,
            occurredAtMs: 1000,
            localDate: LocalDate.today(),
            note: 'Biryani split',
          ),
          FriendSplit(
            id: 's2',
            friendName: 'Sneha',
            amountPaise: 5000,
            direction: SplitDirection.youOwe,
            occurredAtMs: 2000,
            localDate: LocalDate.today(),
            note: 'Lab xerox',
          ),
        ],
      );

  return ProviderScope(
    overrides: [
      ledgerProvider.overrideWith(() => _MockLedgerNotifier(sampleLedger)),
    ],
    child: TokenScope(
      tokens: PaperTokens.light,
      child: MaterialApp(
        theme: PocketTheme.of(Brightness.light),
        home: Scaffold(body: child),
      ),
    ),
  );
}

class _MockLedgerNotifier extends LedgerNotifier {
  _MockLedgerNotifier(this._initial);
  Ledger _initial;

  @override
  Future<Ledger> build() async => _initial;

  @override
  Future<void> deleteTxn(String id) async {
    final current = state.valueOrNull ?? _initial;
    _initial = current.copyWith(
      transactions: current.transactions.where((t) => t.id != id).toList(),
    );
    state = AsyncData(_initial);
  }

  @override
  Future<void> updateTxn(Txn txn) async {
    final current = state.valueOrNull ?? _initial;
    _initial = current.copyWith(
      transactions: current.transactions.map((t) => t.id == txn.id ? txn : t).toList(),
    );
    state = AsyncData(_initial);
  }

  @override
  Future<void> restoreTxn(Txn txn) async {
    final current = state.valueOrNull ?? _initial;
    if (!current.transactions.any((t) => t.id == txn.id)) {
      _initial = current.copyWith(
        transactions: [txn, ...current.transactions],
      );
      state = AsyncData(_initial);
    }
  }
}

void main() {
  test('spoken rupees', () {
    expect(Money.spokenRupees(161200), 'rupees one thousand six hundred twelve');
  });

  testWidgets('AllowanceMeter renders with under/over ratios without error', (tester) async {
    await tester.pumpWidget(
      TokenScope(
        tokens: PaperTokens.light,
        child: const MaterialApp(
          home: Scaffold(
            body: AllowanceMeter(ratio: 0.5, caption: '₹40 of ₹80 left'),
          ),
        ),
      ),
    );
    expect(find.text('₹40 of ₹80 left'), findsOneWidget);
  });

  testWidgets('AmountPad quick add buttons work correctly', (tester) async {
    var current = const AmountValue(rupeeDigits: '20', paise: 0);

    await tester.pumpWidget(
      TokenScope(
        tokens: PaperTokens.light,
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return AmountPad(
                  value: current,
                  onChanged: (val) => setState(() => current = val),
                );
              },
            ),
          ),
        ),
      ),
    );

    // Tap +₹50
    await tester.tap(find.text('+₹50'));
    await tester.pump();
    expect(current.rupeeDigits, '70');

    // Tap +₹10
    await tester.tap(find.text('+₹10'));
    await tester.pump();
    expect(current.rupeeDigits, '80');
  });

  testWidgets('AmountPad clearOnFirstDigit replaces prefilled value instead of appending', (tester) async {
    var current = const AmountValue(rupeeDigits: '1000', paise: 0);
    var isFirst = true;

    await tester.pumpWidget(
      TokenScope(
        tokens: PaperTokens.light,
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return AmountPad(
                  value: current,
                  clearOnFirstDigit: isFirst,
                  onFirstDigitCleared: () => setState(() => isFirst = false),
                  onChanged: (val) => setState(() => current = val),
                );
              },
            ),
          ),
        ),
      ),
    );

    // Tap '5'
    await tester.tap(find.text('5'));
    await tester.pump();
    // Replaced 1000 with 5, NOT 10005!
    expect(current.rupeeDigits, '5');
    expect(isFirst, false);

    // Tap '0'
    await tester.tap(find.text('0'));
    await tester.pump();
    expect(current.rupeeDigits, '50');

    // Tap '0'
    await tester.tap(find.text('0'));
    await tester.pump();
    expect(current.rupeeDigits, '500');
  });

  testWidgets('TodayScreen renders allowance, category tabs, and transaction rows', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const TodayScreen()));
    await tester.pumpAndSettle();

    // Verify presence of category tabs
    expect(find.text('All · ₹55'), findsOneWidget);
    expect(find.text('Food · ₹40'), findsOneWidget);
    expect(find.text('Snacks · ₹15'), findsOneWidget);
    expect(find.text('Study'), findsOneWidget);
    expect(find.text('Misc'), findsOneWidget);

    // Verify transactions are listed
    expect(find.text('Canteen Thali'), findsOneWidget);
    expect(find.text('Chai & Samosa'), findsOneWidget);
    // Outing transaction should NOT be on Today screen
    expect(find.text('Trek Bus Fare'), findsNothing);
  });

  testWidgets('TodayScreen swipe right opens quick re-categorize sheet and re-categorizes', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const TodayScreen()));
    await tester.pumpAndSettle();

    // Swipe right on 'Canteen Thali'
    await tester.drag(find.text('Canteen Thali'), const Offset(300, 0));
    await tester.pumpAndSettle();

    // Quick category bottom sheet appears
    expect(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('Re-categorize')),
      findsOneWidget,
    );
    expect(find.text('Canteen Thali · ₹40'), findsOneWidget);

    // Tap 'Snacks' category in sheet
    final snacksOption = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('Snacks'),
    );
    expect(snacksOption, findsOneWidget);
    await tester.tap(snacksOption);
    await tester.pumpAndSettle();

    // Feedback toast is shown
    expect(find.text('Moved to Snacks'), findsOneWidget);
  });

  testWidgets('TodayScreen swipe left deletes transaction with UNDO option', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const TodayScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Canteen Thali'), findsOneWidget);

    // Swipe left to dismiss and delete
    await tester.drag(find.text('Canteen Thali'), const Offset(-400, 0));
    await tester.pumpAndSettle();

    // Canteen Thali is deleted from view
    expect(find.text('Canteen Thali'), findsNothing);
    expect(find.text('UNDO'), findsOneWidget);

    // Tap UNDO
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();

    // Transaction is restored
    expect(find.text('Canteen Thali'), findsOneWidget);
  });

  testWidgets('OutingsScreen renders outings card with extra total and items', (tester) async {
    await tester.pumpWidget(_wrap(const OutingsScreen()));
    await tester.pumpAndSettle();

    // Verify outing title and extra spend
    expect(find.text('Nandi Hills Trek'), findsOneWidget);
    expect(find.text('Trek Bus Fare'), findsOneWidget);
    expect(find.text('₹450'), findsWidgets);
  });

  testWidgets('OutingsScreen allows deleting spend with confirmation and UNDO', (tester) async {
    final outing = Outing(
      id: 'out_test',
      title: 'Weekend Camp',
      localDate: LocalDate.today(),
      note: '',
    );
    final txn = Txn(
      id: 't_camp_1',
      amountPaise: 35000,
      direction: Direction.debit,
      occurredAtMs: DateTime.now().millisecondsSinceEpoch,
      localDate: LocalDate.today(),
      merchant: 'Tent Rental',
      categoryId: 'misc',
      bucket: Bucket.outing,
      outingId: 'out_test',
      note: 'Tent Rental',
    );

    final testLedger = Ledger(
      settings: const Settings(stipendPaise: 100000, cycleStartDay: 1, hideAmounts: false, onboarded: true),
      categories: const [],
      transactions: [txn],
      outings: [outing],
    );

    await tester.pumpWidget(_wrap(const OutingsScreen(), ledger: testLedger));
    await tester.pumpAndSettle();

    expect(find.text('Weekend Camp'), findsOneWidget);
    expect(find.text('Tent Rental'), findsOneWidget);

    // Find and tap delete button
    final deleteBtn = find.byTooltip('Delete spend');
    expect(deleteBtn, findsOneWidget);
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();

    // Verify confirmation dialog
    expect(find.text('Delete spend?'), findsOneWidget);
    expect(find.text('Remove "Tent Rental" (₹350) from "Weekend Camp"?'), findsOneWidget);

    // Confirm deletion
    await tester.tap(find.text(Copy.remove));
    await tester.pumpAndSettle();

    // Verify spend is deleted from screen and UNDO snackbar appears
    expect(find.text('Tent Rental'), findsNothing);
    expect(find.text('UNDO'), findsOneWidget);

    // Tap UNDO
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();

    // Verify spend restored
    expect(find.text('Tent Rental'), findsOneWidget);
  });

  testWidgets('OutingsScreen renders past outings from previous cycle correctly', (tester) async {
    final prevMonthOuting = Outing(
      id: 'out_prev',
      title: 'Other Expenses',
      localDate: const LocalDate(2026, 10, 31),
      note: '',
    );
    final prevTxn = Txn(
      id: 't_out_1',
      amountPaise: 52500,
      direction: Direction.debit,
      occurredAtMs: 1000,
      localDate: const LocalDate(2026, 10, 31),
      merchant: 'Treat',
      categoryId: 'misc',
      bucket: Bucket.outing,
      outingId: 'out_prev',
      note: '',
    );

    final ledgerWithPastOuting = Ledger(
      settings: const Settings(
        stipendPaise: 100000,
        cycleStartDay: 1,
        hideAmounts: false,
        onboarded: true,
      ),
      categories: const [],
      transactions: [prevTxn],
      outings: [prevMonthOuting],
    );

    await tester.pumpWidget(_wrap(const OutingsScreen(), ledger: ledgerWithPastOuting));
    await tester.pumpAndSettle();

    // Verify past outings are clearly displayed
    expect(find.text('Past Trips & Outings'), findsOneWidget);
    expect(find.text('Other Expenses'), findsOneWidget);
    expect(find.text('Treat'), findsOneWidget);
    expect(find.text('₹525'), findsWidgets);
  });

  testWidgets('InsightsScreen renders pacing card, chart, and category proportions', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const InsightsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Monthly stipend'), findsOneWidget);
    expect(find.text('Visual Analytics'), findsOneWidget);
    expect(find.text('7-Day Bars'), findsOneWidget);
    expect(find.text('By category'), findsOneWidget);
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Snacks'), findsOneWidget);
  });

  testWidgets('SplitsScreen renders friend balances, tabs, and settle actions', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const SplitsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Overall: You get back'), findsOneWidget);
    expect(find.text('Rahul'), findsOneWidget);
    expect(find.text('Sneha'), findsOneWidget);
    expect(find.text('Settle Up'), findsWidgets);
  });

  testWidgets('AppShell renders pending Slice transactions badge in AppBar and opens review sheet', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final sample = Ledger(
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
      transactions: const [],
      outings: const [],
      pendingInbox: [
        PendingTransaction(
          id: 'p-1',
          amountPaise: 24000,
          direction: Direction.debit,
          occurredAtMs: DateTime.now().millisecondsSinceEpoch,
          localDate: LocalDate.today(),
          merchant: 'Ramesh Canteen',
          rawSource: 'slice_email',
          messageId: 'slice-msg-1',
        ),
      ],
    );

    await tester.pumpWidget(_wrap(const AppShell(), ledger: sample));
    await tester.pumpAndSettle();

    // Verify presence of Slice inbox pill in AppBar
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    expect(find.text('1 new'), findsOneWidget);

    // Tap the inbox pill to open the review sheet
    await tester.tap(find.byIcon(Icons.inbox_outlined));
    await tester.pumpAndSettle();

    // Verify sheet content
    expect(find.text('Recent Transactions'), findsOneWidget);
    expect(find.text('What was this for?'), findsOneWidget);
    expect(find.text('Just me'), findsOneWidget);
    expect(find.text('Split with friends'), findsOneWidget);
  });

  testWidgets('AppShell renders all 4 tabs including Settings tab and navigates correctly', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const AppShell()));
    await tester.pumpAndSettle();

    // Verify all 4 bottom navigation tabs are present
    expect(find.text('Today'), findsWidgets);
    expect(find.text('Splits'), findsWidgets);
    expect(find.text('Outings'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);

    // Tap on Splits tab
    await tester.tap(find.text('Splits'));
    await tester.pumpAndSettle();

    // Verify Splits screen content is now shown
    expect(find.text('Overall: You get back'), findsOneWidget);
    expect(find.text('Add Split'), findsOneWidget);

    // Tap on Settings tab
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    // Verify Settings tab shows dropdown sections
    expect(find.text('THIS CYCLE & INSIGHTS'), findsOneWidget);
    expect(find.text('This Cycle & Insights'), findsOneWidget);
    expect(find.text('BUDGET & PACING'), findsOneWidget);
    expect(find.text('Budget & Pacing'), findsOneWidget);
    expect(find.text('APPEARANCE & PRIVACY'), findsOneWidget);
    expect(find.text('Appearance & Privacy'), findsOneWidget);

    // Expand This Cycle & Insights dropdown
    await tester.tap(find.text('This Cycle & Insights'));
    await tester.pumpAndSettle();
    expect(find.text('Visual Analytics'), findsOneWidget);
  });

  testWidgets('LockScreen renders when biometric is enabled and user is locked', (tester) async {
    var unlocked = false;
    await tester.pumpWidget(
      TokenScope(
        tokens: PaperTokens.light,
        child: MaterialApp(
          home: LockScreen(
            onUnlock: () async => unlocked = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Pocket is locked'), findsOneWidget);
    expect(find.text('Unlock with Biometrics / PIN'), findsOneWidget);

    await tester.tap(find.text('Unlock with Biometrics / PIN'));
    expect(unlocked, isTrue);
  });

  testWidgets('AppShell allows sliding horizontally to navigate between tabs', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const AppShell()));
    await tester.pumpAndSettle();

    // Swipe left on the screen (from Today to Splits)
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();

    // Verify Splits screen is active
    expect(find.text('Overall: You get back'), findsOneWidget);
  });

  testWidgets('TodayScreen Weekly and Monthly modes organize spendings into days with headers and empty days', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const TodayScreen()));
    await tester.pumpAndSettle();

    // In Daily mode: verify transactions are visible directly
    expect(find.text('Canteen Thali'), findsOneWidget);
    expect(find.text('Chai & Samosa'), findsOneWidget);
    // In Daily mode, there is no "Nothing spent" row
    expect(find.text('— Nothing spent —'), findsNothing);

    // Switch to Weekly mode ('W')
    await tester.tap(find.text('W'));
    await tester.pumpAndSettle();

    // Verify Today day header appears (e.g. "Today, ...")
    expect(find.textContaining('Today, '), findsOneWidget);
    expect(find.text('Canteen Thali'), findsOneWidget);
    // In Weekly mode, previous days of the week without spends show empty indicator
    expect(find.text('— Nothing spent —'), findsWidgets);

    // Switch to Monthly mode ('M')
    await tester.tap(find.text('M'));
    await tester.pumpAndSettle();

    // Verify Today day header still appears in month view
    expect(find.textContaining('Today, '), findsOneWidget);
    expect(find.text('Canteen Thali'), findsOneWidget);
    expect(find.text('— Nothing spent —'), findsWidgets);

    // Verify swipe to delete still works in grouped mode
    await tester.drag(find.text('Canteen Thali'), const Offset(-400, 0));
    await tester.pumpAndSettle();

    expect(find.text('Canteen Thali'), findsNothing);
    expect(find.text('UNDO'), findsOneWidget);

    // Tap UNDO and verify restored
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();
    expect(find.text('Canteen Thali'), findsOneWidget);
  });

  testWidgets('TodayScreen overspent banner is dismissable via the close button', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final overspentTxn = Txn(
      id: 't_over_1',
      amountPaise: 50000,
      direction: Direction.debit,
      occurredAtMs: DateTime.now().millisecondsSinceEpoch,
      localDate: LocalDate.today(),
      merchant: 'Expensive Dinner',
      categoryId: 'food',
      bucket: Bucket.daily,
      note: 'Big dinner',
    );

    final overspentLedger = Ledger(
      settings: const Settings(
        stipendPaise: 3000,
        cycleStartDay: 1,
        hideAmounts: false,
        onboarded: true,
      ),
      categories: [Category(id: 'food', name: 'Food', icon: 'food', isSystem: true, sortOrder: 0)],
      transactions: [overspentTxn],
      outings: const [],
    );

    await tester.pumpWidget(_wrap(const TodayScreen(), ledger: overspentLedger));
    await tester.pumpAndSettle();

    // Verify overspent banner is present
    expect(find.byTooltip('Dismiss banner'), findsOneWidget);
    expect(find.textContaining('Reclassify spend to Outings'), findsOneWidget);

    // Tap dismiss
    await tester.tap(find.byTooltip('Dismiss banner'));
    await tester.pumpAndSettle();

    // Verify overspent banner is dismissed
    expect(find.byTooltip('Dismiss banner'), findsNothing);
    expect(find.textContaining('Reclassify spend to Outings'), findsNothing);
  });

  testWidgets('InsightsScreen allows switching to previous month cycle and shows past spend', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final today = LocalDate.today();
    final currentCycle = PayCycle.containing(today, 1);
    final prevCycle = currentCycle.previous(1);
    final prevDate = prevCycle.start.addDays(5);

    final testLedger = Ledger(
      settings: const Settings(
        stipendPaise: 2000000,
        cycleStartDay: 1,
        hideAmounts: false,
        onboarded: true,
      ),
      categories: const [
        Category(id: 'food', name: 'Food', icon: 'food', isSystem: true, sortOrder: 0),
      ],
      transactions: [
        Txn(
          id: 'cur_t',
          amountPaise: 12000,
          direction: Direction.debit,
          occurredAtMs: DateTime.now().millisecondsSinceEpoch,
          localDate: today,
          merchant: 'Current Lunch',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: '',
        ),
        Txn(
          id: 'prev_t',
          amountPaise: 99900,
          direction: Direction.debit,
          occurredAtMs: prevDate.dateTime.millisecondsSinceEpoch,
          localDate: prevDate,
          merchant: 'Prev Month Dinner',
          categoryId: 'food',
          bucket: Bucket.daily,
          note: '',
        ),
      ],
      outings: const [],
    );

    await tester.pumpWidget(_wrap(const InsightsScreen(), ledger: testLedger));
    await tester.pumpAndSettle();

    expect(find.text('₹120'), findsWidgets);
    expect(find.text('₹999'), findsNothing);

    // Step back to previous month
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();

    expect(find.text('Past'), findsOneWidget);
    expect(find.text('₹999'), findsWidgets);
  });

  testWidgets('OutingsScreen card exposes Export button opening PDF and Excel options', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const OutingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Export'), findsOneWidget);
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();

    expect(find.text('Export "Nandi Hills Trek"'), findsOneWidget);
    expect(find.text('Export as PDF Statement'), findsOneWidget);
    expect(find.text('Export as Excel / Sheets (.csv)'), findsOneWidget);
  });

  testWidgets('SplitsScreen opens Friend Passbook Statement and Trip Split sheets cleanly', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrap(const SplitsScreen()));
    await tester.pumpAndSettle();

    // Open Trip Split from Splits header
    expect(find.text('Trip Split'), findsOneWidget);
    await tester.tap(find.text('Trip Split'));
    await tester.pumpAndSettle();
    expect(find.text('Trip Group Split'), findsOneWidget);
    expect(find.text('1. Participants (1)'), findsOneWidget);

    // Close Trip Split sheet
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    // Open Passbook Statement for a friend
    await tester.tap(find.byTooltip('Passbook Statement').first);
    await tester.pumpAndSettle();
    expect(find.text('Total Credit(+)'), findsOneWidget);
    expect(find.text('Total Debit(-)'), findsOneWidget);
    expect(find.text('Net Balance'), findsOneWidget);
  });
}


