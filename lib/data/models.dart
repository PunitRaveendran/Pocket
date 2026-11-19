import 'package:flutter/foundation.dart' show listEquals, mapEquals;

import '../core/dates.dart';
import '../core/slice_email_parser.dart';

enum Direction { debit, credit }

enum Bucket { daily, outing }

class Category {
  const Category({
    required this.id,
    required this.name,
    required this.icon,
    required this.isSystem,
    required this.sortOrder,
  });

  final String id;
  final String name;
  final String icon;
  final bool isSystem;
  final int sortOrder;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Category &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          icon == other.icon &&
          isSystem == other.isSystem &&
          sortOrder == other.sortOrder;

  @override
  int get hashCode => Object.hash(id, name, icon, isSystem, sortOrder);
}

class Outing {
  const Outing({
    required this.id,
    required this.title,
    required this.localDate,
    required this.note,
  });

  final String id;
  final String title;
  final LocalDate localDate;
  final String note;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Outing &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          localDate == other.localDate &&
          note == other.note;

  @override
  int get hashCode => Object.hash(id, title, localDate, note);
}

class Txn {
  const Txn({
    required this.id,
    required this.amountPaise,
    required this.direction,
    required this.occurredAtMs,
    required this.localDate,
    required this.merchant,
    required this.categoryId,
    required this.bucket,
    this.outingId,
    required this.note,
  });

  final String id;
  final int amountPaise;
  final Direction direction;
  final int occurredAtMs;
  final LocalDate localDate;
  final String merchant;
  final String categoryId;
  final Bucket bucket;
  final String? outingId;
  final String note;

  int get signedPaise => direction == Direction.debit ? amountPaise : -amountPaise;

  DateTime get occurredAt => DateTime.fromMillisecondsSinceEpoch(occurredAtMs);

  /// Primary title for the transaction row (Line 1).
  String displayTitle(String fallbackCategoryName) {
    if (merchant.trim().isNotEmpty) {
      return merchant.trim();
    }
    return fallbackCategoryName;
  }

  /// Recipient or alias for the transaction (Line 2).
  /// Strips redundant prefixes if present so the recipient name is clean.
  String? get displayRecipient {
    if (note.trim().isEmpty) return null;
    var clean = note.trim();
    if (clean.startsWith('Slice · ')) {
      clean = clean.substring('Slice · '.length).trim();
    } else if (clean.startsWith('Slice UPI · ')) {
      clean = clean.substring('Slice UPI · '.length).trim();
    } else if (clean.startsWith('Slice UPI')) {
      clean = clean.substring('Slice UPI'.length).trim();
      if (clean.startsWith('·')) clean = clean.substring(1).trim();
    } else if (clean.startsWith('From ')) {
      clean = clean.substring('From '.length).trim();
    } else if (clean.startsWith('To: ')) {
      clean = clean.substring('To: '.length).trim();
    } else if (clean.startsWith('To ')) {
      clean = clean.substring('To '.length).trim();
    }
    return clean.isNotEmpty ? clean : null;
  }

  Txn copyWith({
    String? id,
    int? amountPaise,
    Direction? direction,
    int? occurredAtMs,
    LocalDate? localDate,
    String? merchant,
    String? categoryId,
    Bucket? bucket,
    String? outingId,
    String? note,
  }) {
    return Txn(
      id: id ?? this.id,
      amountPaise: amountPaise ?? this.amountPaise,
      direction: direction ?? this.direction,
      occurredAtMs: occurredAtMs ?? this.occurredAtMs,
      localDate: localDate ?? this.localDate,
      merchant: merchant ?? this.merchant,
      categoryId: categoryId ?? this.categoryId,
      bucket: bucket ?? this.bucket,
      outingId: outingId ?? this.outingId,
      note: note ?? this.note,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Txn &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          amountPaise == other.amountPaise &&
          direction == other.direction &&
          occurredAtMs == other.occurredAtMs &&
          localDate == other.localDate &&
          merchant == other.merchant &&
          categoryId == other.categoryId &&
          bucket == other.bucket &&
          outingId == other.outingId &&
          note == other.note;

  @override
  int get hashCode => Object.hash(
        id,
        amountPaise,
        direction,
        occurredAtMs,
        localDate,
        merchant,
        categoryId,
        bucket,
        outingId,
        note,
      );
}

enum PacingMode { daily, weekly, monthly }

enum SplitDirection { youAreOwed, youOwe }

class FriendSplit {
  const FriendSplit({
    required this.id,
    required this.friendName,
    required this.amountPaise,
    required this.direction,
    required this.occurredAtMs,
    required this.localDate,
    this.note = '',
    this.isSettled = false,
    this.settledAtMs,
  });

  final String id;
  final String friendName;
  final int amountPaise;
  final SplitDirection direction;
  final int occurredAtMs;
  final LocalDate localDate;
  final String note;
  final bool isSettled;
  final int? settledAtMs;

  int get signedPaise => direction == SplitDirection.youAreOwed ? amountPaise : -amountPaise;

  DateTime get occurredAt => DateTime.fromMillisecondsSinceEpoch(occurredAtMs);
  DateTime? get settledAt =>
      settledAtMs != null ? DateTime.fromMillisecondsSinceEpoch(settledAtMs!) : null;

  FriendSplit copyWith({
    String? id,
    String? friendName,
    int? amountPaise,
    SplitDirection? direction,
    int? occurredAtMs,
    LocalDate? localDate,
    String? note,
    bool? isSettled,
    int? settledAtMs,
  }) {
    return FriendSplit(
      id: id ?? this.id,
      friendName: friendName ?? this.friendName,
      amountPaise: amountPaise ?? this.amountPaise,
      direction: direction ?? this.direction,
      occurredAtMs: occurredAtMs ?? this.occurredAtMs,
      localDate: localDate ?? this.localDate,
      note: note ?? this.note,
      isSettled: isSettled ?? this.isSettled,
      settledAtMs: settledAtMs ?? this.settledAtMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FriendSplit &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          friendName == other.friendName &&
          amountPaise == other.amountPaise &&
          direction == other.direction &&
          occurredAtMs == other.occurredAtMs &&
          localDate == other.localDate &&
          note == other.note &&
          isSettled == other.isSettled &&
          settledAtMs == other.settledAtMs;

  @override
  int get hashCode => Object.hash(
        id,
        friendName,
        amountPaise,
        direction,
        occurredAtMs,
        localDate,
        note,
        isSettled,
        settledAtMs,
      );
}

enum LeftoverPolicy { dynamicDistribute, outingsPiggyBank }

enum AppThemeMode {
  system,
  dune,
  duneNight,
  sakura,
  sakuraNight,
  sakuraNoir,
  linen,
  seafoam,
  paperwhite,
  paperblack,
  champagne,
  graphite,
  moss,
  light,
  dark,
  velvet,
  oatMilk,
  rosePine,
  eucalyptus,
  matcha,
  espresso,
  nordic,
  pine,
  lavender,
  amber,
  oled,
  cyberpunk,
}

class FixedDeduction {
  const FixedDeduction({
    required this.id,
    required this.title,
    required this.amountPaise,
    this.isEnabled = true,
  });

  final String id;
  final String title;
  final int amountPaise;
  final bool isEnabled;

  FixedDeduction copyWith({
    String? id,
    String? title,
    int? amountPaise,
    bool? isEnabled,
  }) {
    return FixedDeduction(
      id: id ?? this.id,
      title: title ?? this.title,
      amountPaise: amountPaise ?? this.amountPaise,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FixedDeduction &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          amountPaise == other.amountPaise &&
          isEnabled == other.isEnabled;

  @override
  int get hashCode => Object.hash(id, title, amountPaise, isEnabled);
}

enum InboxStatus { pending, approved, dismissed }

class PendingTransaction {
  const PendingTransaction({
    required this.id,
    required this.amountPaise,
    required this.direction,
    required this.occurredAtMs,
    required this.localDate,
    required this.merchant,
    this.suggestedCategoryId,
    required this.rawSource,
    this.messageId,
    this.status = InboxStatus.pending,
  });

  final String id;
  final int amountPaise;
  final Direction direction;
  final int occurredAtMs;
  final LocalDate localDate;
  final String merchant;
  final String? suggestedCategoryId;
  final String rawSource;
  final String? messageId;
  final InboxStatus status;

  DateTime get occurredAt => DateTime.fromMillisecondsSinceEpoch(occurredAtMs);

  PendingTransaction copyWith({
    String? id,
    int? amountPaise,
    Direction? direction,
    int? occurredAtMs,
    LocalDate? localDate,
    String? merchant,
    String? suggestedCategoryId,
    String? rawSource,
    String? messageId,
    InboxStatus? status,
  }) {
    return PendingTransaction(
      id: id ?? this.id,
      amountPaise: amountPaise ?? this.amountPaise,
      direction: direction ?? this.direction,
      occurredAtMs: occurredAtMs ?? this.occurredAtMs,
      localDate: localDate ?? this.localDate,
      merchant: merchant ?? this.merchant,
      suggestedCategoryId: suggestedCategoryId ?? this.suggestedCategoryId,
      rawSource: rawSource ?? this.rawSource,
      messageId: messageId ?? this.messageId,
      status: status ?? this.status,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PendingTransaction &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          amountPaise == other.amountPaise &&
          direction == other.direction &&
          occurredAtMs == other.occurredAtMs &&
          localDate == other.localDate &&
          merchant == other.merchant &&
          suggestedCategoryId == other.suggestedCategoryId &&
          rawSource == other.rawSource &&
          messageId == other.messageId &&
          status == other.status;

  @override
  int get hashCode => Object.hash(
        id,
        amountPaise,
        direction,
        occurredAtMs,
        localDate,
        merchant,
        suggestedCategoryId,
        rawSource,
        messageId,
        status,
      );
}

class Settings {
  const Settings({
    required this.stipendPaise,
    required this.cycleStartDay,
    required this.hideAmounts,
    required this.onboarded,
    this.pacingMode = PacingMode.daily,
    this.leftoverPolicy = LeftoverPolicy.dynamicDistribute,
    this.biometricEnabled = false,
    this.fixedDeductions = const [],
    this.appThemeMode = AppThemeMode.system,
    this.rolloverUnspent = true,
    this.cycleAdjustments = const {},
    this.emailSyncAddress = '',
    this.emailSyncAppPassword = '',
    this.emailSyncSender = BankPresets.defaultSendersString,
    this.emailSyncActiveBanks = const ['slice'],
    this.emailSyncEnabled = false,
    this.emailSyncLastSyncedMs,
    this.smsSyncEnabled = false,
    this.smsSyncLastSyncedMs,
  });

  final int stipendPaise;
  final int cycleStartDay;
  final bool hideAmounts;
  final bool onboarded;
  final PacingMode pacingMode;
  final LeftoverPolicy leftoverPolicy;
  final bool biometricEnabled;
  final List<FixedDeduction> fixedDeductions;
  final AppThemeMode appThemeMode;
  final bool rolloverUnspent;
  final Map<String, int> cycleAdjustments;
  final String emailSyncAddress;
  final String emailSyncAppPassword;
  final String emailSyncSender;
  final List<String> emailSyncActiveBanks;
  final bool emailSyncEnabled;
  final int? emailSyncLastSyncedMs;
  final bool smsSyncEnabled;
  final int? smsSyncLastSyncedMs;

  int get totalFixedDeductionsPaise =>
      fixedDeductions.where((d) => d.isEnabled).fold(0, (sum, d) => sum + d.amountPaise);

  int get effectiveStipendPaise =>
      (stipendPaise - totalFixedDeductionsPaise).clamp(0, 999999999);

  /// Resolves which bank sender email addresses to monitor based on active banks.
  /// If active banks includes 'slice' only, this yields Slice senders exclusively.
  List<String> get resolvedEmailSenders {
    if (emailSyncActiveBanks.isNotEmpty) {
      return BankPresets.sendersForBanks(emailSyncActiveBanks);
    }
    final raw = emailSyncSender
        .split(RegExp(r'[,;]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return raw.isNotEmpty ? raw : BankPresets.slice.senders;
  }

  Settings copyWith({
    int? stipendPaise,
    int? cycleStartDay,
    bool? hideAmounts,
    bool? onboarded,
    PacingMode? pacingMode,
    LeftoverPolicy? leftoverPolicy,
    bool? biometricEnabled,
    List<FixedDeduction>? fixedDeductions,
    AppThemeMode? appThemeMode,
    bool? rolloverUnspent,
    Map<String, int>? cycleAdjustments,
    String? emailSyncAddress,
    String? emailSyncAppPassword,
    String? emailSyncSender,
    List<String>? emailSyncActiveBanks,
    bool? emailSyncEnabled,
    int? emailSyncLastSyncedMs,
    bool? smsSyncEnabled,
    int? smsSyncLastSyncedMs,
  }) {
    return Settings(
      stipendPaise: stipendPaise ?? this.stipendPaise,
      cycleStartDay: cycleStartDay ?? this.cycleStartDay,
      hideAmounts: hideAmounts ?? this.hideAmounts,
      onboarded: onboarded ?? this.onboarded,
      pacingMode: pacingMode ?? this.pacingMode,
      leftoverPolicy: leftoverPolicy ?? this.leftoverPolicy,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      fixedDeductions: fixedDeductions ?? this.fixedDeductions,
      appThemeMode: appThemeMode ?? this.appThemeMode,
      rolloverUnspent: rolloverUnspent ?? this.rolloverUnspent,
      cycleAdjustments: cycleAdjustments ?? this.cycleAdjustments,
      emailSyncAddress: emailSyncAddress ?? this.emailSyncAddress,
      emailSyncAppPassword: emailSyncAppPassword ?? this.emailSyncAppPassword,
      emailSyncSender: emailSyncSender ?? this.emailSyncSender,
      emailSyncActiveBanks: emailSyncActiveBanks ?? this.emailSyncActiveBanks,
      emailSyncEnabled: emailSyncEnabled ?? this.emailSyncEnabled,
      emailSyncLastSyncedMs: emailSyncLastSyncedMs ?? this.emailSyncLastSyncedMs,
      smsSyncEnabled: smsSyncEnabled ?? this.smsSyncEnabled,
      smsSyncLastSyncedMs: smsSyncLastSyncedMs ?? this.smsSyncLastSyncedMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Settings &&
          runtimeType == other.runtimeType &&
          stipendPaise == other.stipendPaise &&
          cycleStartDay == other.cycleStartDay &&
          hideAmounts == other.hideAmounts &&
          onboarded == other.onboarded &&
          pacingMode == other.pacingMode &&
          leftoverPolicy == other.leftoverPolicy &&
          biometricEnabled == other.biometricEnabled &&
          appThemeMode == other.appThemeMode &&
          rolloverUnspent == other.rolloverUnspent &&
          mapEquals(cycleAdjustments, other.cycleAdjustments) &&
          emailSyncAddress == other.emailSyncAddress &&
          emailSyncAppPassword == other.emailSyncAppPassword &&
          emailSyncSender == other.emailSyncSender &&
          listEquals(emailSyncActiveBanks, other.emailSyncActiveBanks) &&
          emailSyncEnabled == other.emailSyncEnabled &&
          emailSyncLastSyncedMs == other.emailSyncLastSyncedMs &&
          smsSyncEnabled == other.smsSyncEnabled &&
          smsSyncLastSyncedMs == other.smsSyncLastSyncedMs &&
          listEquals(fixedDeductions, other.fixedDeductions);

  @override
  int get hashCode => Object.hash(
        stipendPaise,
        cycleStartDay,
        hideAmounts,
        onboarded,
        pacingMode,
        leftoverPolicy,
        biometricEnabled,
        appThemeMode,
        rolloverUnspent,
        Object.hashAll(cycleAdjustments.entries.map((e) => Object.hash(e.key, e.value))),
        emailSyncAddress,
        emailSyncAppPassword,
        emailSyncSender,
        Object.hashAll(emailSyncActiveBanks),
        emailSyncEnabled,
        emailSyncLastSyncedMs,
        smsSyncEnabled,
        smsSyncLastSyncedMs,
        Object.hashAll(fixedDeductions),
      );

  static const defaults = Settings(
    stipendPaise: 250000,
    cycleStartDay: 1,
    hideAmounts: false,
    onboarded: false,
    pacingMode: PacingMode.daily,
    leftoverPolicy: LeftoverPolicy.dynamicDistribute,
    biometricEnabled: false,
    fixedDeductions: [],
    appThemeMode: AppThemeMode.system,
    rolloverUnspent: true,
    emailSyncAddress: '',
    emailSyncAppPassword: '',
    emailSyncSender: BankPresets.defaultSendersString,
    emailSyncActiveBanks: ['slice'],
    emailSyncEnabled: false,
    emailSyncLastSyncedMs: null,
  );
}

const Set<String> kGenericMerchantBlacklist = {
  'slice credit',
  'bank credit',
  'hdfc credit',
  'sbi credit',
  'icici credit',
  'axis credit',
  'kotak credit',
  'jupiter credit',
  'federal bank credit',
  'slice payment',
  'bank payment',
  'hdfc payment',
  'sbi payment',
  'icici payment',
  'axis payment',
  'kotak payment',
  'jupiter payment',
  'federal bank payment',
  'credit',
  'payment',
  'transfer',
  'upi credit',
  'upi payment',
  'upi transfer',
};

bool isGenericMerchant(String name) {
  final clean = name.trim().toLowerCase();
  if (clean.length < 3) return true;
  return kGenericMerchantBlacklist.contains(clean);
}

class Ledger {
  const Ledger({
    required this.settings,
    required this.categories,
    required this.transactions,
    required this.outings,
    this.friendSplits = const [],
    this.pendingInbox = const [],
    this.savedFriends = const [],
    this.merchantAliases = const {},
  });

  final Settings settings;
  final List<Category> categories;
  final List<Txn> transactions;
  final List<Outing> outings;
  final List<FriendSplit> friendSplits;
  final List<PendingTransaction> pendingInbox;
  final List<String> savedFriends;
  final Map<String, String> merchantAliases;

  List<Txn> get liveTxns => transactions;

  /// Combined deduplicated friend names from both explicitly saved friends and past splits
  List<String> get allFriendSuggestions {
    final seen = <String>{};
    final result = <String>[];
    for (final f in savedFriends) {
      final t = f.trim();
      if (t.isNotEmpty && seen.add(t.toLowerCase())) {
        result.add(t);
      }
    }
    for (final s in friendSplits) {
      final t = s.friendName.trim();
      if (t.isNotEmpty && seen.add(t.toLowerCase())) {
        result.add(t);
      }
    }
    return result;
  }

  /// Resolves raw bank sender/receiver name (e.g. "SNEH NIPOON SHETH", "SWIGGY INSTAMART HYD")
  /// to user's learned friendly display alias (e.g. "Sneh", "Instamart").
  String resolveMerchantName(String raw) {
    final clean = raw.trim().toLowerCase();
    if (clean.isEmpty || isGenericMerchant(clean)) return raw;

    // 1. Exact match in learned aliases
    if (merchantAliases.containsKey(clean)) {
      return merchantAliases[clean]!;
    }

    // 2. Substring match
    for (final entry in merchantAliases.entries) {
      if (entry.key.length < 4 || isGenericMerchant(entry.key)) continue;
      if (clean == entry.key ||
          clean.contains(entry.key) ||
          (clean.length >= 4 && entry.key.contains(clean))) {
        return entry.value;
      }
    }

    // 3. Match against friend suggestions if friend's name is a distinct word in raw name
    final rawWords = clean.split(RegExp(r'\s+')).where((w) => w.length >= 3).toList();
    for (final f in allFriendSuggestions) {
      final fLower = f.toLowerCase();
      if (rawWords.contains(fLower)) {
        return f;
      }
    }

    return raw;
  }

  int get totalOwedToMePaise => friendSplits
      .where((s) => !s.isSettled && s.direction == SplitDirection.youAreOwed)
      .fold(0, (sum, s) => sum + s.amountPaise);

  int get totalIOwePaise => friendSplits
      .where((s) => !s.isSettled && s.direction == SplitDirection.youOwe)
      .fold(0, (sum, s) => sum + s.amountPaise);

  int get netFriendBalancePaise => totalOwedToMePaise - totalIOwePaise;

  Category? categoryById(String id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  Outing? outingById(String id) {
    for (final o in outings) {
      if (o.id == id) return o;
    }
    return null;
  }

  Ledger copyWith({
    Settings? settings,
    List<Category>? categories,
    List<Txn>? transactions,
    List<Outing>? outings,
    List<FriendSplit>? friendSplits,
    List<PendingTransaction>? pendingInbox,
    List<String>? savedFriends,
    Map<String, String>? merchantAliases,
  }) {
    return Ledger(
      settings: settings ?? this.settings,
      categories: categories ?? this.categories,
      transactions: transactions ?? this.transactions,
      outings: outings ?? this.outings,
      friendSplits: friendSplits ?? this.friendSplits,
      pendingInbox: pendingInbox ?? this.pendingInbox,
      savedFriends: savedFriends ?? this.savedFriends,
      merchantAliases: merchantAliases ?? this.merchantAliases,
    );
  }
}
