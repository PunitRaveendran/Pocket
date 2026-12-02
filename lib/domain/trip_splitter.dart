import '../core/dates.dart';
import '../data/models.dart';

class TripExpense {
  const TripExpense({
    required this.id,
    required this.title,
    required this.paidBy,
    required this.amountPaise,
    required this.splitAmong,
    required this.occurredAtMs,
    this.note = '',
  });

  final String id;
  final String title;
  final String paidBy;
  final int amountPaise;
  final List<String> splitAmong;
  final int occurredAtMs;
  final String note;

  DateTime get occurredAt => DateTime.fromMillisecondsSinceEpoch(occurredAtMs);
}

class PersonTripBalance {
  const PersonTripBalance({
    required this.name,
    required this.totalPaidPaise,
    required this.fairSharePaise,
  });

  final String name;
  final int totalPaidPaise;
  final int fairSharePaise;

  /// Positive means this person should receive money; negative means they owe money.
  int get netPaise => totalPaidPaise - fairSharePaise;
}

class TripSettlementTransfer {
  const TripSettlementTransfer({
    required this.from,
    required this.to,
    required this.amountPaise,
  });

  final String from;
  final String to;
  final int amountPaise;
}

class TripSettlementSummary {
  const TripSettlementSummary({
    required this.totalExpensePaise,
    required this.balances,
    required this.transfers,
  });

  final int totalExpensePaise;
  final List<PersonTripBalance> balances;
  final List<TripSettlementTransfer> transfers;
}

class TripSplitEngine {
  const TripSplitEngine._();

  /// Computes exact integer-paise per-person totals and minimal "Who Owes Whom"
  /// settlement transfers for a trip or group session.
  static TripSettlementSummary settle({
    required List<String> participants,
    required List<TripExpense> expenses,
  }) {
    final orderedNames = <String>[];
    final seen = <String>{};

    void addParticipant(String raw) {
      final name = raw.trim();
      if (name.isEmpty) return;
      final key = name.toLowerCase();
      if (seen.add(key)) {
        orderedNames.add(name);
      }
    }

    for (final p in participants) {
      addParticipant(p);
    }
    for (final e in expenses) {
      addParticipant(e.paidBy);
      for (final m in e.splitAmong) {
        addParticipant(m);
      }
    }

    final paidMap = <String, int>{for (final n in orderedNames) n.toLowerCase(): 0};
    final shareMap = <String, int>{for (final n in orderedNames) n.toLowerCase(): 0};
    final canonicalName = <String, String>{for (final n in orderedNames) n.toLowerCase(): n};

    var totalPaise = 0;

    for (final e in expenses) {
      if (e.amountPaise <= 0) continue;
      final payerKey = e.paidBy.trim().toLowerCase();
      if (!paidMap.containsKey(payerKey)) continue;

      final targetKeys = (e.splitAmong.isEmpty ? orderedNames : e.splitAmong)
          .map((n) => n.trim().toLowerCase())
          .where((k) => shareMap.containsKey(k))
          .toSet()
          .toList();

      if (targetKeys.isEmpty) continue;

      totalPaise += e.amountPaise;
      paidMap[payerKey] = (paidMap[payerKey] ?? 0) + e.amountPaise;

      final baseShare = e.amountPaise ~/ targetKeys.length;
      var rem = e.amountPaise % targetKeys.length;
      for (final k in targetKeys) {
        final extra = rem > 0 ? 1 : 0;
        if (rem > 0) rem--;
        shareMap[k] = (shareMap[k] ?? 0) + baseShare + extra;
      }
    }

    final balances = orderedNames.map((name) {
      final k = name.toLowerCase();
      return PersonTripBalance(
        name: canonicalName[k] ?? name,
        totalPaidPaise: paidMap[k] ?? 0,
        fairSharePaise: shareMap[k] ?? 0,
      );
    }).toList();

    // Build creditor & debtor buckets for greedy minimal transfers
    final creditors = <({String name, int rem})>[];
    final debtors = <({String name, int rem})>[];

    for (final b in balances) {
      if (b.netPaise > 0) {
        creditors.add((name: b.name, rem: b.netPaise));
      } else if (b.netPaise < 0) {
        debtors.add((name: b.name, rem: -b.netPaise));
      }
    }

    creditors.sort((a, b) => b.rem.compareTo(a.rem));
    debtors.sort((a, b) => b.rem.compareTo(a.rem));

    final transfers = <TripSettlementTransfer>[];
    var ci = 0;
    var di = 0;
    var cRem = creditors.isNotEmpty ? creditors[0].rem : 0;
    var dRem = debtors.isNotEmpty ? debtors[0].rem : 0;

    while (ci < creditors.length && di < debtors.length) {
      final pay = cRem < dRem ? cRem : dRem;
      if (pay > 0) {
        transfers.add(TripSettlementTransfer(
          from: debtors[di].name,
          to: creditors[ci].name,
          amountPaise: pay,
        ));
      }
      cRem -= pay;
      dRem -= pay;
      if (cRem == 0) {
        ci++;
        if (ci < creditors.length) cRem = creditors[ci].rem;
      }
      if (dRem == 0) {
        di++;
        if (di < debtors.length) dRem = debtors[di].rem;
      }
    }

    return TripSettlementSummary(
      totalExpensePaise: totalPaise,
      balances: balances,
      transfers: transfers,
    );
  }
}

class FriendPassbookEntry {
  const FriendPassbookEntry({
    required this.split,
    required this.debitPaise,
    required this.creditPaise,
    required this.runningBalancePaise,
  });

  final FriendSplit split;

  /// Amount you owe the friend on this entry (reduces your net balance).
  final int debitPaise;

  /// Amount the friend owes you on this entry (increases your net balance).
  final int creditPaise;

  /// Cumulative running balance (positive = friend owes you, negative = you owe friend).
  final int runningBalancePaise;
}

class FriendPassbook {
  const FriendPassbook({
    required this.friendName,
    required this.entries,
    required this.totalCreditPaise,
    required this.totalDebitPaise,
    required this.netBalancePaise,
    required this.asOfDate,
  });

  final String friendName;
  final List<FriendPassbookEntry> entries;
  final int totalCreditPaise;
  final int totalDebitPaise;
  final int netBalancePaise;
  final LocalDate asOfDate;

  factory FriendPassbook.fromSplits({
    required String friendName,
    required List<FriendSplit> splits,
    LocalDate? asOfDate,
  }) {
    final sorted = List<FriendSplit>.from(splits)
      ..sort((a, b) {
        final cmp = a.occurredAtMs.compareTo(b.occurredAtMs);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    var running = 0;
    var totalCredit = 0;
    var totalDebit = 0;
    final entries = <FriendPassbookEntry>[];

    for (final s in sorted) {
      final credit = s.direction == SplitDirection.youAreOwed ? s.amountPaise : 0;
      final debit = s.direction == SplitDirection.youOwe ? s.amountPaise : 0;
      totalCredit += credit;
      totalDebit += debit;
      running += credit - debit;

      entries.add(FriendPassbookEntry(
        split: s,
        debitPaise: debit,
        creditPaise: credit,
        runningBalancePaise: running,
      ));
    }

    final resolvedDate = asOfDate ??
        (sorted.isNotEmpty ? sorted.last.localDate : LocalDate.today());

    return FriendPassbook(
      friendName: friendName,
      entries: entries,
      totalCreditPaise: totalCredit,
      totalDebitPaise: totalDebit,
      netBalancePaise: running,
      asOfDate: resolvedDate,
    );
  }
}

