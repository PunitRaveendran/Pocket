import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/bank_statement_pdf_parser.dart';
import '../core/dates.dart';
import '../core/keystore_service.dart';
import '../core/money.dart';
import '../core/slice_email_parser.dart';
import 'database.dart';
import 'models.dart';

const _uuid = Uuid();

class PdfImportSummary {
  const PdfImportSummary({
    required this.importedCount,
    required this.skippedDuplicateCount,
    required this.importedTxns,
  });

  final int importedCount;
  final int skippedDuplicateCount;
  final List<Txn> importedTxns;
}

class PocketRepository {
  PocketRepository(this._db, {this.inMemory = false});
  final PocketDatabase _db;
  final bool inMemory;

  bool get _isInMemory => kIsWeb || inMemory;

  static const systemCategories = [
    Category(id: 'food', name: 'Food', icon: 'food', isSystem: true, sortOrder: 0),
    Category(id: 'snacks', name: 'Snacks', icon: 'snacks', isSystem: true, sortOrder: 1),
    Category(id: 'study', name: 'Study', icon: 'study', isSystem: true, sortOrder: 2),
    Category(id: 'misc', name: 'Misc', icon: 'misc', isSystem: true, sortOrder: 3),
    Category(id: 'income', name: 'Top-Up', icon: 'savings', isSystem: true, sortOrder: 4),
  ];

  // In-memory backing for web browser preview
  static Settings _webSettings = const Settings(
    stipendPaise: 250000,
    cycleStartDay: 1,
    hideAmounts: false,
    onboarded: true,
    pacingMode: PacingMode.daily,
  );
  static final List<Category> _webCategories = List.of(systemCategories);
  static final List<Outing> _webOutings = [
    Outing(
      id: 'o-sample',
      title: 'Weekend Trek to Nandi Hills',
      localDate: LocalDate.today(),
      note: 'Trip with batchmates',
    ),
  ];
  static final List<Txn> _webTxns = [
    Txn(
      id: 't-1',
      amountPaise: 4000,
      direction: Direction.debit,
      occurredAtMs: DateTime.now().subtract(const Duration(hours: 3)).millisecondsSinceEpoch,
      localDate: LocalDate.today(),
      merchant: 'Canteen Thali',
      categoryId: 'food',
      bucket: Bucket.daily,
      note: 'Lunch',
    ),
    Txn(
      id: 't-2',
      amountPaise: 1500,
      direction: Direction.debit,
      occurredAtMs: DateTime.now().subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
      localDate: LocalDate.today(),
      merchant: 'Chai & Samosa',
      categoryId: 'snacks',
      bucket: Bucket.daily,
      note: 'Evening snack',
    ),
    Txn(
      id: 't-3',
      amountPaise: 35000,
      direction: Direction.debit,
      occurredAtMs: DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      localDate: LocalDate.today(),
      merchant: 'Trek Bus Fare',
      categoryId: 'misc',
      bucket: Bucket.outing,
      outingId: 'o-sample',
      note: 'Bus booking',
    ),
  ];
  static final List<FriendSplit> _webSplits = [
    FriendSplit(
      id: 's-1',
      friendName: 'Rahul',
      amountPaise: 12000,
      direction: SplitDirection.youAreOwed,
      occurredAtMs: DateTime.now().subtract(const Duration(hours: 4)).millisecondsSinceEpoch,
      localDate: LocalDate.today(),
      note: 'Biryani split at canteen',
      isSettled: false,
    ),
    FriendSplit(
      id: 's-2',
      friendName: 'Sneha',
      amountPaise: 5000,
      direction: SplitDirection.youOwe,
      occurredAtMs: DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      localDate: LocalDate.today(),
      note: 'Xerox & lab manual',
      isSettled: false,
    ),
  ];
  static final List<FixedDeduction> _webDeductions = [
    const FixedDeduction(
      id: 'fd-1',
      title: 'College Bus Pass',
      amountPaise: 40000,
      isEnabled: true,
    ),
    const FixedDeduction(
      id: 'fd-2',
      title: 'Mobile Data Recharge',
      amountPaise: 29900,
      isEnabled: true,
    ),
  ];

  static final List<String> _webFriends = ['Surya', 'Punit', 'Sneh', 'Rahul'];
  static final List<PendingTransaction> _webPendingInbox = [];
  static final Map<String, String> _webMerchantMemory = {};
  static final Map<String, String> _webMerchantAliases = {};

  static const Set<String> genericMerchantBlacklist = {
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

  static bool isGenericMerchant(String name) {
    final clean = name.trim().toLowerCase();
    if (clean.length < 3) return true;
    return genericMerchantBlacklist.contains(clean);
  }

  Future<Ledger> load() async {
    if (_isInMemory) {
      return Ledger(
        settings: _webSettings.copyWith(fixedDeductions: List.of(_webDeductions)),
        categories: List.of(_webCategories),
        transactions: List.of(
          _webTxns.where((t) => t.merchant != 'Balance Adjustment' && t.merchant != 'Manual Balance Adjustment'),
        ),
        outings: List.of(_webOutings),
        friendSplits: List.of(_webSplits),
        pendingInbox: List.of(_webPendingInbox.where((p) => p.status == InboxStatus.pending)),
        savedFriends: List.of(_webFriends),
        merchantAliases: Map.of(_webMerchantAliases),
      );
    }

    final db = await _db.db;
    await _ensureSeed(db);

    final results = await Future.wait([
      db.query(
        'fixed_deductions',
        where: 'deleted_at IS NULL',
        orderBy: 'title ASC',
      ),
      db.query('settings'),
      db.query('categories', orderBy: 'sort_order ASC'),
      db.query(
        'outings',
        where: 'deleted_at IS NULL',
        orderBy: 'local_date DESC, title ASC',
      ),
      db.query(
        'txns',
        where: 'deleted_at IS NULL',
        orderBy: 'occurred_at DESC',
      ),
      db.query(
        'friend_splits',
        where: 'deleted_at IS NULL',
        orderBy: 'occurred_at DESC',
      ),
      db.query(
        'pending_inbox',
        where: 'status = ?',
        whereArgs: ['pending'],
        orderBy: 'occurred_at DESC',
      ),
      db.query('friends', orderBy: 'name COLLATE NOCASE ASC'),
      db.query('merchant_aliases', orderBy: 'last_used_at DESC'),
    ]);

    final dedRows = results[0];
    final settingRows = results[1];
    final catRows = results[2];
    final outingRows = results[3];
    final txnRows = results[4];
    final splitRows = results[5];
    final inboxRows = results[6];
    final friendRows = results[7];
    final aliasRows = results.length > 8 ? results[8] : const <Map<String, Object?>>[];

    final deductions = dedRows.map(_deductionFromRow).toList();
    final map = {for (final r in settingRows) r['key'] as String: r['value'] as String};
    final aliasMap = {
      for (final r in aliasRows)
        (r['raw_merchant_clean'] as String? ?? ''): (r['display_name'] as String? ?? ''),
    }..remove('');

    // Purge any generic fallback names accidentally saved as aliases
    final corruptedKeys = aliasMap.keys.where(isGenericMerchant).toList();
    if (corruptedKeys.isNotEmpty) {
      for (final badKey in corruptedKeys) {
        aliasMap.remove(badKey);
        db.delete('merchant_aliases', where: 'raw_merchant_clean = ?', whereArgs: [badKey]);
      }
    }

    String appPassword = '';
    final encPassword = map['email_sync_app_password_enc'];
    if (encPassword != null && encPassword.isNotEmpty) {
      appPassword = await KeystoreService.instance.decrypt(encPassword);
    } else if (map['email_sync_app_password'] != null) {
      appPassword = map['email_sync_app_password']!;
    }

    Map<String, int> cycleAdjustments = {};
    if (map['cycle_adjustments'] != null && map['cycle_adjustments']!.isNotEmpty) {
      try {
        final decoded = jsonDecode(map['cycle_adjustments']!) as Map<String, dynamic>;
        cycleAdjustments = decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
      } catch (_) {}
    }

    final settings = Settings(
      stipendPaise: int.parse(map['stipend_paise'] ?? '${Settings.defaults.stipendPaise}'),
      cycleStartDay: int.parse(map['cycle_start_day'] ?? '${Settings.defaults.cycleStartDay}'),
      hideAmounts: map['hide_amounts'] == '1',
      onboarded: map['onboarded'] == '1',
      pacingMode: map['pacing_mode'] == 'monthly'
          ? PacingMode.monthly
          : map['pacing_mode'] == 'weekly'
              ? PacingMode.weekly
              : PacingMode.daily,
      leftoverPolicy: map['leftover_policy'] == 'outingsPiggyBank'
          ? LeftoverPolicy.outingsPiggyBank
          : LeftoverPolicy.dynamicDistribute,
      biometricEnabled: map['biometric_enabled'] == '1',
      fixedDeductions: deductions,
      appThemeMode: AppThemeMode.values.firstWhere(
        (m) => m.name == map['app_theme_mode'],
        orElse: () => AppThemeMode.system,
      ),
      rolloverUnspent: map['rollover_unspent'] != '0',
      cycleAdjustments: cycleAdjustments,
      emailSyncAddress: map['email_sync_address'] ?? '',
      emailSyncAppPassword: appPassword,
      emailSyncSender: map['email_sync_sender'] ?? BankPresets.defaultSendersString,
      emailSyncActiveBanks: (map['email_sync_active_banks'] != null && map['email_sync_active_banks']!.isNotEmpty)
          ? map['email_sync_active_banks']!.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
          : const ['slice'],
      emailSyncEnabled: map['email_sync_enabled'] == '1',
      emailSyncLastSyncedMs: int.tryParse(map['email_sync_last_synced_ms'] ?? ''),
      smsSyncEnabled: map['sms_sync_enabled'] == '1',
      smsSyncLastSyncedMs: int.tryParse(map['sms_sync_last_synced_ms'] ?? ''),
    );

    final categories = catRows
        .map(
          (r) => Category(
            id: r['id'] as String,
            name: r['name'] as String,
            icon: r['icon'] as String,
            isSystem: (r['is_system'] as int) == 1,
            sortOrder: r['sort_order'] as int,
          ),
        )
        .toList();

    final outings = outingRows
        .map(
          (r) => Outing(
            id: r['id'] as String,
            title: r['title'] as String,
            localDate: LocalDate.parse(r['local_date'] as String),
            note: r['note'] as String,
          ),
        )
        .toList();

    final txns = txnRows
        .map(_txnFromRow)
        .where((t) => t.merchant != 'Balance Adjustment' && t.merchant != 'Manual Balance Adjustment')
        .toList();
    final splits = splitRows.map(_splitFromRow).toList();
    final inbox = inboxRows.map(_pendingFromRow).toList();
    final savedFriends = friendRows.map((r) => r['name'] as String).toList();

    return Ledger(
      settings: settings,
      categories: categories,
      transactions: txns,
      outings: outings,
      friendSplits: splits,
      pendingInbox: inbox,
      savedFriends: savedFriends,
      merchantAliases: aliasMap,
    );
  }

  Future<void> saveSettings(Settings s) async {
    if (_isInMemory) {
      _webSettings = s;
      return;
    }

    final db = await _db.db;
    Future<void> put(String k, String v) =>
        db.insert('settings', {'key': k, 'value': v}, conflictAlgorithm: ConflictAlgorithm.replace);
    await put('stipend_paise', '${s.stipendPaise}');
    await put('cycle_start_day', '${s.cycleStartDay}');
    await put('hide_amounts', s.hideAmounts ? '1' : '0');
    await put('onboarded', s.onboarded ? '1' : '0');
    await put('pacing_mode', s.pacingMode.name);
    await put('leftover_policy', s.leftoverPolicy.name);
    await put('biometric_enabled', s.biometricEnabled ? '1' : '0');
    await put('app_theme_mode', s.appThemeMode.name);
    await put('rollover_unspent', s.rolloverUnspent ? '1' : '0');
    await put('cycle_adjustments', jsonEncode(s.cycleAdjustments));
    await put('email_sync_address', s.emailSyncAddress);
    if (s.emailSyncAppPassword.isNotEmpty) {
      final encrypted = await KeystoreService.instance.encrypt(s.emailSyncAppPassword);
      await put('email_sync_app_password_enc', encrypted);
      await db.delete('settings', where: 'key = ?', whereArgs: ['email_sync_app_password']);
    } else {
      await put('email_sync_app_password_enc', '');
      await db.delete('settings', where: 'key = ?', whereArgs: ['email_sync_app_password']);
    }
    await put('email_sync_sender', s.emailSyncSender);
    await put('email_sync_active_banks', s.emailSyncActiveBanks.join(','));
    await put('email_sync_enabled', s.emailSyncEnabled ? '1' : '0');
    if (s.emailSyncLastSyncedMs != null) {
      await put('email_sync_last_synced_ms', '${s.emailSyncLastSyncedMs}');
    }
    await put('sms_sync_enabled', s.smsSyncEnabled ? '1' : '0');
    if (s.smsSyncLastSyncedMs != null) {
      await put('sms_sync_last_synced_ms', '${s.smsSyncLastSyncedMs}');
    }
  }

  Future<void> addCategory(String name, {String icon = 'custom'}) async {
    final cat = Category(
      id: _uuid.v4(),
      name: name.trim(),
      icon: icon,
      isSystem: false,
      sortOrder: _webCategories.length,
    );

    if (_isInMemory) {
      _webCategories.add(cat);
      return;
    }

    final db = await _db.db;
    final max = Sqflite.firstIntValue(
          await db.rawQuery('SELECT MAX(sort_order) FROM categories'),
        ) ??
        0;
    await db.insert('categories', {
      'id': cat.id,
      'name': cat.name,
      'icon': cat.icon,
      'is_system': 0,
      'sort_order': max + 1,
    });
  }

  Future<void> deleteCategory(String id) async {
    if (_isInMemory) {
      for (var i = 0; i < _webTxns.length; i++) {
        if (_webTxns[i].categoryId == id) {
          final old = _webTxns[i];
          _webTxns[i] = Txn(
            id: old.id,
            amountPaise: old.amountPaise,
            direction: old.direction,
            occurredAtMs: old.occurredAtMs,
            localDate: old.localDate,
            merchant: old.merchant,
            categoryId: 'misc',
            bucket: old.bucket,
            outingId: old.outingId,
            note: old.note,
          );
        }
      }
      _webCategories.removeWhere((c) => c.id == id && !c.isSystem);
      return;
    }

    final db = await _db.db;
    await db.transaction((txn) async {
      await txn.update(
        'txns',
        {'category_id': 'misc'},
        where: 'category_id = ?',
        whereArgs: [id],
      );
      await txn.delete('categories', where: 'id = ? AND is_system = 0', whereArgs: [id]);
    });
  }

  Future<void> reorderCategories(List<String> orderedIds) async {
    if (_isInMemory) {
      final map = {for (var i = 0; i < orderedIds.length; i++) orderedIds[i]: i};
      _webCategories.sort((a, b) => (map[a.id] ?? 999).compareTo(map[b.id] ?? 999));
      for (var i = 0; i < _webCategories.length; i++) {
        final c = _webCategories[i];
        _webCategories[i] = Category(
          id: c.id,
          name: c.name,
          icon: c.icon,
          isSystem: c.isSystem,
          sortOrder: i,
        );
      }
      return;
    }

    final db = await _db.db;
    final batch = db.batch();
    for (var i = 0; i < orderedIds.length; i++) {
      batch.update(
        'categories',
        {'sort_order': i},
        where: 'id = ?',
        whereArgs: [orderedIds[i]],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> addFriend(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    if (_isInMemory) {
      if (!_webFriends.any((f) => f.toLowerCase() == trimmed.toLowerCase())) {
        _webFriends.add(trimmed);
      }
      return;
    }

    final db = await _db.db;
    await db.insert(
      'friends',
      {
        'id': _uuid.v4(),
        'name': trimmed,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> deleteFriend(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    if (_isInMemory) {
      _webFriends.removeWhere((f) => f.toLowerCase() == trimmed.toLowerCase());
      return;
    }

    final db = await _db.db;
    await db.delete(
      'friends',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [trimmed],
    );
  }

  Future<Txn> addTxn({
    required int amountPaise,
    required Direction direction,
    required LocalDate localDate,
    required String merchant,
    required String categoryId,
    required Bucket bucket,
    String? outingId,
    String note = '',
    DateTime? occurredAt,
  }) async {
    final txn = Txn(
      id: _uuid.v4(),
      amountPaise: amountPaise,
      direction: direction,
      occurredAtMs: (occurredAt ?? DateTime.now()).millisecondsSinceEpoch,
      localDate: localDate,
      merchant: merchant.trim(),
      categoryId: categoryId,
      bucket: bucket,
      outingId: outingId,
      note: note.trim(),
    );

    if (_isInMemory) {
      _webTxns.insert(0, txn);
      return txn;
    }

    final db = await _db.db;
    await db.insert('txns', _txnToRow(txn));
    return txn;
  }

  Future<void> updateTxn(Txn txn) async {
    if (_isInMemory) {
      final index = _webTxns.indexWhere((t) => t.id == txn.id);
      if (index != -1) _webTxns[index] = txn;
      return;
    }

    final db = await _db.db;
    await db.update('txns', _txnToRow(txn), where: 'id = ?', whereArgs: [txn.id]);
  }

  Future<void> softDeleteTxn(String id) async {
    if (_isInMemory) {
      final removed = _webTxns.where((t) => t.id == id).toList();
      _webTxns.removeWhere((t) => t.id == id);
      _webPendingInbox.removeWhere((p) => p.rawSource == 'pdf_statement' && p.id == id);
      for (final r in removed) {
        _webPendingInbox.removeWhere(
          (p) =>
              p.rawSource == 'pdf_statement' &&
              p.occurredAtMs == r.occurredAtMs &&
              p.amountPaise == r.amountPaise &&
              p.localDate == r.localDate,
        );
      }
      return;
    }

    final db = await _db.db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'txns',
        columns: ['occurred_at', 'amount_paise', 'local_date'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      await txn.update(
        'txns',
        {'deleted_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'pending_inbox',
        where: 'id = ? AND raw_source = ?',
        whereArgs: [id, 'pdf_statement'],
      );
      if (rows.isNotEmpty) {
        final r = rows.first;
        await txn.delete(
          'pending_inbox',
          where: 'raw_source = ? AND occurred_at = ? AND amount_paise = ? AND local_date = ?',
          whereArgs: [
            'pdf_statement',
            r['occurred_at'],
            r['amount_paise'],
            r['local_date'],
          ],
        );
      }
    });
  }

  Future<void> deleteTransactionsByIds(List<String> ids) async {
    if (ids.isEmpty) return;
    if (_isInMemory) {
      final idSet = ids.toSet();
      final removed = _webTxns.where((t) => idSet.contains(t.id)).toList();
      _webTxns.removeWhere((t) => idSet.contains(t.id));
      _webPendingInbox.removeWhere(
        (p) => p.rawSource == 'pdf_statement' && idSet.contains(p.id),
      );
      for (final r in removed) {
        _webPendingInbox.removeWhere(
          (p) =>
              p.rawSource == 'pdf_statement' &&
              p.occurredAtMs == r.occurredAtMs &&
              p.amountPaise == r.amountPaise &&
              p.localDate == r.localDate,
        );
      }
      return;
    }

    final db = await _db.db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      for (final id in ids) {
        final rows = await txn.query(
          'txns',
          columns: ['occurred_at', 'amount_paise', 'local_date'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        await txn.update(
          'txns',
          {'deleted_at': now},
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.delete(
          'pending_inbox',
          where: 'id = ? AND raw_source = ?',
          whereArgs: [id, 'pdf_statement'],
        );
        if (rows.isNotEmpty) {
          final r = rows.first;
          await txn.delete(
            'pending_inbox',
            where: 'raw_source = ? AND occurred_at = ? AND amount_paise = ? AND local_date = ?',
            whereArgs: [
              'pdf_statement',
              r['occurred_at'],
              r['amount_paise'],
              r['local_date'],
            ],
          );
        }
      }
    });
  }

  /// Returns IDs of active transactions that originated from a PDF bank statement import.
  Future<Set<String>> getPdfImportedTxnIds() async {
    if (_isInMemory) {
      final markers = _webPendingInbox.where((p) => p.rawSource == 'pdf_statement').toList();
      final result = <String>{};
      for (final t in _webTxns) {
        final matched = markers.any(
          (m) =>
              m.id == t.id ||
              (m.occurredAtMs == t.occurredAtMs &&
                  m.amountPaise == t.amountPaise &&
                  m.localDate == t.localDate),
        );
        if (matched) result.add(t.id);
      }
      return result;
    }

    final db = await _db.db;
    final markerRows = await db.query(
      'pending_inbox',
      columns: ['id', 'occurred_at', 'amount_paise', 'local_date'],
      where: 'raw_source = ?',
      whereArgs: ['pdf_statement'],
    );
    if (markerRows.isEmpty) return const {};

    final markerIds = markerRows.map((m) => m['id'] as String).toSet();
    final markerKeys = markerRows
        .map((m) => '${m['occurred_at']}_${m['amount_paise']}_${m['local_date']}')
        .toSet();

    final txnRows = await db.query(
      'txns',
      columns: ['id', 'occurred_at', 'amount_paise', 'local_date'],
      where: 'deleted_at IS NULL',
    );
    final result = <String>{};
    for (final r in txnRows) {
      final id = r['id'] as String;
      final key = '${r['occurred_at']}_${r['amount_paise']}_${r['local_date']}';
      if (markerIds.contains(id) || markerKeys.contains(key)) {
        result.add(id);
      }
    }
    return result;
  }

  /// Removes all transactions imported via PDF statements and clears their dedup markers.
  Future<int> clearPdfImportedTransactions() async {
    final ids = await getPdfImportedTxnIds();
    if (_isInMemory) {
      _webTxns.removeWhere((t) => ids.contains(t.id));
      _webPendingInbox.removeWhere((p) => p.rawSource == 'pdf_statement');
      return ids.length;
    }

    final db = await _db.db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      for (final id in ids) {
        await txn.update(
          'txns',
          {'deleted_at': now},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      await txn.delete(
        'pending_inbox',
        where: 'raw_source = ?',
        whereArgs: ['pdf_statement'],
      );
    });
    return ids.length;
  }

  /// Returns live row counts across the SQLite database tables for inspection.
  Future<Map<String, int>> getDatabaseTableSummary() async {
    if (_isInMemory) {
      return {
        'Transactions (active)': _webTxns.length,
        'Transactions (deleted)': 0,
        'PDF import markers': _webPendingInbox.where((p) => p.rawSource == 'pdf_statement').length,
        'Pending inbox': _webPendingInbox.where((p) => p.status == InboxStatus.pending).length,
        'Outings': _webOutings.length,
        'Friend splits': _webSplits.length,
        'Categories': _webCategories.length,
        'Merchant aliases': _webMerchantAliases.length,
        'Saved friends': _webFriends.length,
      };
    }

    final db = await _db.db;
    Future<int> count(String sql, [List<Object?>? args]) async =>
        Sqflite.firstIntValue(await db.rawQuery(sql, args)) ?? 0;

    return {
      'Transactions (active)': await count('SELECT COUNT(*) FROM txns WHERE deleted_at IS NULL'),
      'Transactions (deleted)': await count('SELECT COUNT(*) FROM txns WHERE deleted_at IS NOT NULL'),
      'PDF import markers': await count("SELECT COUNT(*) FROM pending_inbox WHERE raw_source = 'pdf_statement'"),
      'Pending inbox': await count("SELECT COUNT(*) FROM pending_inbox WHERE status = 'pending'"),
      'Outings': await count('SELECT COUNT(*) FROM outings WHERE deleted_at IS NULL'),
      'Friend splits': await count('SELECT COUNT(*) FROM friend_splits WHERE deleted_at IS NULL'),
      'Categories': await count('SELECT COUNT(*) FROM categories'),
      'Merchant aliases': await count('SELECT COUNT(*) FROM merchant_aliases'),
      'Merchant category memory': await count('SELECT COUNT(*) FROM merchant_memory'),
      'Saved friends': await count('SELECT COUNT(*) FROM friends'),
    };
  }

  Future<void> restoreTxn(Txn txn) async {
    if (_isInMemory) {
      if (!_webTxns.any((t) => t.id == txn.id)) {
        _webTxns.insert(0, txn);
      }
      return;
    }

    final db = await _db.db;
    await db.update(
      'txns',
      {'deleted_at': null},
      where: 'id = ?',
      whereArgs: [txn.id],
    );
  }

  Future<Outing> addOuting({
    required String title,
    required LocalDate localDate,
    String note = '',
  }) async {
    final outing = Outing(
      id: _uuid.v4(),
      title: title.trim(),
      localDate: localDate,
      note: note.trim(),
    );

    if (_isInMemory) {
      _webOutings.insert(0, outing);
      return outing;
    }

    final db = await _db.db;
    await db.insert('outings', {
      'id': outing.id,
      'title': outing.title,
      'local_date': outing.localDate.ymd,
      'note': outing.note,
    });
    return outing;
  }

  Future<void> softDeleteOuting(String id) async {
    if (_isInMemory) {
      _webOutings.removeWhere((o) => o.id == id);
      _webTxns.removeWhere((t) => t.outingId == id);
      return;
    }

    final db = await _db.db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      await txn.update('outings', {'deleted_at': now}, where: 'id = ?', whereArgs: [id]);
      await txn.update('txns', {'deleted_at': now}, where: 'outing_id = ?', whereArgs: [id]);
    });
  }

  Future<void> updateOuting(Outing outing) async {
    if (_isInMemory) {
      final index = _webOutings.indexWhere((o) => o.id == outing.id);
      if (index != -1) _webOutings[index] = outing;
      return;
    }

    final db = await _db.db;
    await db.update(
      'outings',
      {
        'title': outing.title.trim(),
        'local_date': outing.localDate.ymd,
        'note': outing.note.trim(),
      },
      where: 'id = ?',
      whereArgs: [outing.id],
    );
  }

  Future<Outing> addOutingWithSpend({
    required String title,
    required int amountPaise,
    required LocalDate date,
    String itemTitle = '',
    String note = '',
    String? existingOutingId,
  }) async {
    if (_isInMemory) {
      final outingId = existingOutingId ?? (await addOuting(title: title, localDate: date, note: note)).id;
      await addTxn(
        amountPaise: amountPaise,
        direction: Direction.debit,
        localDate: date,
        merchant: itemTitle.isNotEmpty ? itemTitle : title,
        categoryId: 'misc',
        bucket: Bucket.outing,
        outingId: outingId,
        note: note,
      );
      return _webOutings.firstWhere((o) => o.id == outingId);
    }

    final db = await _db.db;
    return await db.transaction((txn) async {
      final String outingId;
      Outing outing;
      if (existingOutingId != null) {
        outingId = existingOutingId;
        final rows = await txn.query('outings', where: 'id = ?', whereArgs: [outingId]);
        outing = rows.isNotEmpty
            ? Outing(
                id: rows.first['id'] as String,
                title: rows.first['title'] as String,
                localDate: LocalDate.parse(rows.first['local_date'] as String),
                note: rows.first['note'] as String,
              )
            : Outing(id: outingId, title: title.trim(), localDate: date, note: note.trim());
      } else {
        outing = Outing(id: _uuid.v4(), title: title.trim(), localDate: date, note: note.trim());
        await txn.insert('outings', {
          'id': outing.id,
          'title': outing.title,
          'local_date': outing.localDate.ymd,
          'note': outing.note,
        });
        outingId = outing.id;
      }

      final txnObj = Txn(
        id: _uuid.v4(),
        amountPaise: amountPaise,
        direction: Direction.debit,
        occurredAtMs: DateTime.now().millisecondsSinceEpoch,
        localDate: date,
        merchant: itemTitle.isNotEmpty ? itemTitle.trim() : title.trim(),
        categoryId: 'misc',
        bucket: Bucket.outing,
        outingId: outingId,
        note: note.trim(),
      );
      await txn.insert('txns', _txnToRow(txnObj));
      return outing;
    });
  }

  Future<void> borrowFromTomorrow({
    required int amountPaise,
    required LocalDate today,
  }) async {
    final tomorrow = today.addDays(1);
    final now = DateTime.now().millisecondsSinceEpoch;
    final creditTxn = Txn(
      id: _uuid.v4(),
      amountPaise: amountPaise,
      direction: Direction.credit,
      occurredAtMs: now,
      localDate: today,
      merchant: "Borrowed from tomorrow's allowance",
      categoryId: 'misc',
      bucket: Bucket.daily,
      note: 'Overspend recovery',
    );
    final debitTxn = Txn(
      id: _uuid.v4(),
      amountPaise: amountPaise,
      direction: Direction.debit,
      occurredAtMs: now + 1,
      localDate: tomorrow,
      merchant: 'Carried forward from yesterday',
      categoryId: 'misc',
      bucket: Bucket.daily,
      note: 'Overspend recovery',
    );

    if (_isInMemory) {
      _webTxns.insert(0, creditTxn);
      _webTxns.insert(0, debitTxn);
      return;
    }

    final db = await _db.db;
    await db.transaction((txn) async {
      await txn.insert('txns', _txnToRow(creditTxn));
      await txn.insert('txns', _txnToRow(debitTxn));
    });
  }

  Future<void> reclassifyTxnAsOuting(Txn txn, {String outingTitle = 'Overspend Splurge'}) async {
    final outing = Outing(
      id: _uuid.v4(),
      title: outingTitle.trim(),
      localDate: txn.localDate,
      note: 'Reclassified from daily (${txn.merchant})',
    );
    final updatedTxn = Txn(
      id: txn.id,
      amountPaise: txn.amountPaise,
      direction: txn.direction,
      occurredAtMs: txn.occurredAtMs,
      localDate: txn.localDate,
      merchant: txn.merchant,
      categoryId: txn.categoryId,
      bucket: Bucket.outing,
      outingId: outing.id,
      note: txn.note,
    );

    if (_isInMemory) {
      _webOutings.insert(0, outing);
      final idx = _webTxns.indexWhere((t) => t.id == txn.id);
      if (idx != -1) _webTxns[idx] = updatedTxn;
      return;
    }

    final db = await _db.db;
    await db.transaction((txnDb) async {
      await txnDb.insert('outings', {
        'id': outing.id,
        'title': outing.title,
        'local_date': outing.localDate.ymd,
        'note': outing.note,
      });
      await txnDb.update('txns', _txnToRow(updatedTxn), where: 'id = ?', whereArgs: [txn.id]);
    });
  }

  Future<FriendSplit> addFriendSplit({
    required String friendName,
    required int amountPaise,
    required SplitDirection direction,
    required LocalDate localDate,
    String note = '',
    DateTime? occurredAt,
    bool deductFromDaily = false,
  }) async {
    final now = (occurredAt ?? DateTime.now()).millisecondsSinceEpoch;
    final split = FriendSplit(
      id: _uuid.v4(),
      friendName: friendName.trim(),
      amountPaise: amountPaise,
      direction: direction,
      occurredAtMs: now,
      localDate: localDate,
      note: note.trim(),
      isSettled: false,
    );

    Txn? dailyTxn;
    if (deductFromDaily && direction == SplitDirection.youAreOwed) {
      dailyTxn = Txn(
        id: _uuid.v4(),
        amountPaise: amountPaise,
        direction: Direction.debit,
        occurredAtMs: now,
        localDate: localDate,
        merchant: 'Lent to ${friendName.trim()}',
        categoryId: 'misc',
        bucket: Bucket.daily,
        note: note.isNotEmpty ? 'Split: $note' : 'Lent to ${friendName.trim()}',
      );
    }

    if (_isInMemory) {
      _webSplits.insert(0, split);
      if (dailyTxn != null) _webTxns.insert(0, dailyTxn);
      return split;
    }

    final db = await _db.db;
    if (dailyTxn != null) {
      await db.transaction((txn) async {
        await txn.insert('friend_splits', _splitToRow(split));
        await txn.insert('txns', _txnToRow(dailyTxn!));
      });
    } else {
      await db.insert('friend_splits', _splitToRow(split));
    }
    return split;
  }

  Future<void> updateFriendSplit(FriendSplit split) async {
    if (_isInMemory) {
      final idx = _webSplits.indexWhere((s) => s.id == split.id);
      if (idx != -1) _webSplits[idx] = split;
      return;
    }

    final db = await _db.db;
    await db.update('friend_splits', _splitToRow(split), where: 'id = ?', whereArgs: [split.id]);
  }

  Future<void> settleFriendSplit(String id, {bool creditDaily = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_isInMemory) {
      final idx = _webSplits.indexWhere((s) => s.id == id);
      if (idx != -1) {
        final old = _webSplits[idx];
        _webSplits[idx] = old.copyWith(isSettled: true, settledAtMs: now);
        if (creditDaily && old.direction == SplitDirection.youAreOwed) {
          await addTxn(
            amountPaise: old.amountPaise,
            direction: Direction.credit,
            localDate: LocalDate.today(),
            merchant: '${old.friendName} settled split',
            categoryId: 'misc',
            bucket: Bucket.daily,
            note: 'Settled split: ${old.note.isNotEmpty ? old.note : old.friendName}',
          );
        }
      }
      return;
    }

    final db = await _db.db;
    await db.transaction((txn) async {
      final rows = await txn.query('friend_splits', where: 'id = ?', whereArgs: [id]);
      if (rows.isNotEmpty) {
        final split = _splitFromRow(rows.first);
        await txn.update(
          'friend_splits',
          {'is_settled': 1, 'settled_at': now},
          where: 'id = ?',
          whereArgs: [id],
        );
        if (creditDaily && split.direction == SplitDirection.youAreOwed) {
          final creditTxn = Txn(
            id: _uuid.v4(),
            amountPaise: split.amountPaise,
            direction: Direction.credit,
            occurredAtMs: now,
            localDate: LocalDate.today(),
            merchant: '${split.friendName} settled split',
            categoryId: 'misc',
            bucket: Bucket.daily,
            note: 'Settled split: ${split.note.isNotEmpty ? split.note : split.friendName}',
          );
          await txn.insert('txns', _txnToRow(creditTxn));
        }
      }
    });
  }

  Future<void> softDeleteFriendSplit(String id) async {
    if (_isInMemory) {
      _webSplits.removeWhere((s) => s.id == id);
      return;
    }

    final db = await _db.db;
    await db.update(
      'friend_splits',
      {'deleted_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> splitBill({
    required int totalAmountPaise,
    required int mySharePaise,
    required List<({String friendName, int amountPaise})> friends,
    required LocalDate date,
    required String categoryId,
    required String merchant,
    String note = '',
    String? pendingInboxId,
    Bucket bucket = Bucket.daily,
    String? outingTitle,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    Outing? newOuting;
    String? outingId;
    if (bucket == Bucket.outing && mySharePaise > 0) {
      final resolvedTitle = (outingTitle != null && outingTitle.trim().isNotEmpty)
          ? outingTitle.trim()
          : (merchant.trim().isNotEmpty ? merchant.trim() : 'Trip Split');
      newOuting = Outing(
        id: _uuid.v4(),
        title: resolvedTitle,
        localDate: date,
        note: note.trim(),
      );
      outingId = newOuting.id;
    }

    Txn? userTxn;
    if (mySharePaise > 0) {
      userTxn = Txn(
        id: _uuid.v4(),
        amountPaise: mySharePaise,
        direction: Direction.debit,
        occurredAtMs: now,
        localDate: date,
        merchant: merchant.isNotEmpty ? merchant : 'Bill Split',
        categoryId: categoryId.isNotEmpty ? categoryId : 'food',
        bucket: bucket,
        outingId: outingId,
        note: note.isNotEmpty
            ? '$note (My share of ${Money.formatPaise(totalAmountPaise)})'
            : 'My share of ${Money.formatPaise(totalAmountPaise)}',
      );
    }

    final newSplits = <FriendSplit>[];
    for (var i = 0; i < friends.length; i++) {
      final f = friends[i];
      if (f.amountPaise <= 0 || f.friendName.trim().isEmpty) continue;
      newSplits.add(
        FriendSplit(
          id: _uuid.v4(),
          friendName: f.friendName.trim(),
          amountPaise: f.amountPaise,
          direction: SplitDirection.youAreOwed,
          occurredAtMs: now + i + 1,
          localDate: date,
          note: merchant.isNotEmpty ? '$merchant split' : (note.isNotEmpty ? note : 'Bill split'),
          isSettled: false,
        ),
      );
    }

    if (_isInMemory) {
      if (newOuting != null) _webOutings.insert(0, newOuting);
      if (userTxn != null) _webTxns.insert(0, userTxn);
      for (final s in newSplits) {
        _webSplits.insert(0, s);
      }
      if (pendingInboxId != null) {
        final idx = _webPendingInbox.indexWhere((p) => p.id == pendingInboxId);
        if (idx != -1) {
          _webPendingInbox[idx] = _webPendingInbox[idx].copyWith(status: InboxStatus.approved);
        }
      }
      if (merchant.isNotEmpty && categoryId.isNotEmpty) {
        await recordMerchantCategory(merchant, categoryId);
      }
      return;
    }

    final db = await _db.db;
    await db.transaction((txn) async {
      if (newOuting != null) {
        await txn.insert('outings', {
          'id': newOuting.id,
          'title': newOuting.title,
          'local_date': newOuting.localDate.ymd,
          'note': newOuting.note,
        });
      }
      if (userTxn != null) {
        await txn.insert('txns', _txnToRow(userTxn));
      }
      for (final s in newSplits) {
        await txn.insert('friend_splits', _splitToRow(s));
      }
      if (pendingInboxId != null) {
        await txn.update(
          'pending_inbox',
          {'status': 'approved'},
          where: 'id = ?',
          whereArgs: [pendingInboxId],
        );
      }
    });

    if (merchant.isNotEmpty && categoryId.isNotEmpty) {
      await recordMerchantCategory(merchant, categoryId);
    }
  }

  Future<void> wipe() async {
    if (_isInMemory) {
      _webSettings = Settings.defaults;
      _webCategories
        ..clear()
        ..addAll(systemCategories);
      _webOutings.clear();
      _webTxns.clear();
      _webSplits.clear();
      _webDeductions.clear();
      _webPendingInbox.clear();
      return;
    }
    await _db.wipe();
  }

  /// Compacts and defragments database pages and re-optimizes query planner statistics.
  Future<void> optimizeDatabase() async {
    if (_isInMemory) return;
    await _db.optimize();
  }

  /// Checks the on-disk storage size of the local database files in bytes.
  Future<int> getStorageSizeBytes() async {
    if (_isInMemory) return 0;
    return await _db.getDatabaseSizeBytes();
  }

  /// Permanently removes soft-deleted records older than [olderThanDays] and vacuums the database.
  Future<int> purgeDeletedRecords({int olderThanDays = 30}) async {
    if (_isInMemory) {
      return 0;
    }
    return await _db.purgeDeletedRecords(olderThanDays: olderThanDays);
  }

  /// Verifies the SQLite database integrity.
  Future<String> checkIntegrity() async {
    if (_isInMemory) return 'ok';
    return await _db.checkIntegrity();
  }

  /// Atomically restores a full backup snapshot within a single SQLite transaction.
  /// If any error occurs during restoration, all changes are automatically rolled back.
  Future<bool> restoreSnapshot({
    required Settings settings,
    required List<Category> customCategories,
    required List<FixedDeduction> fixedDeductions,
    required List<Outing> outings,
    required List<Txn> transactions,
    required List<FriendSplit> friendSplits,
    List<String> savedFriends = const [],
    Map<String, int> systemCategorySortOrders = const {},
    Map<String, String> merchantAliases = const {},
  }) async {
    if (_isInMemory) {
      _webSettings = settings;
      final sysCategories = systemCategories.map((c) {
        final order = systemCategorySortOrders[c.id];
        return Category(
          id: c.id,
          name: c.name,
          icon: c.icon,
          isSystem: c.isSystem,
          sortOrder: order ?? c.sortOrder,
        );
      }).toList();
      _webCategories
        ..clear()
        ..addAll(sysCategories)
        ..addAll(customCategories)
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      _webDeductions
        ..clear()
        ..addAll(fixedDeductions);
      _webOutings
        ..clear()
        ..addAll(outings);
      _webTxns
        ..clear()
        ..addAll(transactions);
      _webSplits
        ..clear()
        ..addAll(friendSplits);
      final allFriends = <String>{
        ...savedFriends,
        ...friendSplits.map((s) => s.friendName.trim()).where((n) => n.isNotEmpty),
      };
      _webFriends
        ..clear()
        ..addAll(allFriends.isNotEmpty ? allFriends : ['Surya', 'Punit', 'Sneh', 'Rahul']);
      _webMerchantAliases
        ..clear()
        ..addAll(merchantAliases);
      return true;
    }

    final db = await _db.db;
    try {
      await db.transaction((txn) async {
        // 1. Wipe existing tables cleanly
        await txn.delete('merchant_aliases');
        await txn.delete('fixed_deductions');
        await txn.delete('friend_splits');
        await txn.delete('friends');
        await txn.delete('txns');
        await txn.delete('outings');
        await txn.delete('categories');
        await txn.delete('settings');

        // 2. Re-seed system categories with restored sort orders
        for (final c in systemCategories) {
          final order = systemCategorySortOrders[c.id] ?? c.sortOrder;
          await txn.insert('categories', {
            'id': c.id,
            'name': c.name,
            'icon': c.icon,
            'is_system': 1,
            'sort_order': order,
          });
        }

        // 3. Re-insert settings
        Future<void> put(String k, String v) =>
            txn.insert('settings', {'key': k, 'value': v}, conflictAlgorithm: ConflictAlgorithm.replace);
        await put('stipend_paise', '${settings.stipendPaise}');
        await put('cycle_start_day', '${settings.cycleStartDay}');
        await put('hide_amounts', settings.hideAmounts ? '1' : '0');
        await put('onboarded', settings.onboarded ? '1' : '0');
        await put('pacing_mode', settings.pacingMode.name);
        await put('leftover_policy', settings.leftoverPolicy.name);
        await put('biometric_enabled', settings.biometricEnabled ? '1' : '0');
        await put('app_theme_mode', settings.appThemeMode.name);
        await put('rollover_unspent', settings.rolloverUnspent ? '1' : '0');
        if (settings.cycleAdjustments.isNotEmpty) {
          await put('cycle_adjustments', jsonEncode(settings.cycleAdjustments));
        }

        // 4. Re-insert custom categories
        for (final c in customCategories) {
          await txn.insert('categories', {
            'id': c.id,
            'name': c.name,
            'icon': c.icon,
            'is_system': 0,
            'sort_order': c.sortOrder,
          });
        }

        // 5. Batch insert fixed deductions
        for (final d in fixedDeductions) {
          await txn.insert('fixed_deductions', _deductionToRow(d));
        }

        // 6. Batch insert outings
        for (final o in outings) {
          await txn.insert('outings', {
            'id': o.id,
            'title': o.title,
            'local_date': o.localDate.ymd,
            'note': o.note,
          });
        }

        // 7. Batch insert transactions
        for (final t in transactions) {
          await txn.insert('txns', _txnToRow(t));
        }

        // 8. Batch insert friend splits
        for (final s in friendSplits) {
          await txn.insert('friend_splits', _splitToRow(s));
        }

        // 9. Batch insert saved friends (combining explicit saved friends + splits friend names)
        final allFriends = <String>{
          ...savedFriends,
          ...friendSplits.map((s) => s.friendName.trim()).where((n) => n.isNotEmpty),
        };
        final friendsToSeed = allFriends.isNotEmpty ? allFriends : ['Surya', 'Punit', 'Sneh', 'Rahul'];
        for (final friend in friendsToSeed) {
          await txn.insert(
            'friends',
            {
              'id': _uuid.v4(),
              'name': friend,
              'created_at': DateTime.now().millisecondsSinceEpoch,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }

        // 10. Batch insert merchant aliases
        for (final entry in merchantAliases.entries) {
          final cleanKey = entry.key.trim().toLowerCase();
          final display = entry.value.trim();
          if (cleanKey.isNotEmpty && display.isNotEmpty) {
            await txn.insert(
              'merchant_aliases',
              {
                'raw_merchant_clean': cleanKey,
                'display_name': display,
                'last_used_at': DateTime.now().millisecondsSinceEpoch,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      });

      await _db.optimize();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _ensureSeed(dynamic db) async {
    final count = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM categories')) ?? 0;
    if (count == 0) {
      for (final c in systemCategories) {
        await db.insert('categories', {
          'id': c.id,
          'name': c.name,
          'icon': c.icon,
          'is_system': 1,
          'sort_order': c.sortOrder,
        });
      }
    }

    final friendCount = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM friends')) ?? 0;
    if (friendCount == 0) {
      for (final name in ['Surya', 'Punit', 'Sneh', 'Rahul']) {
        await db.insert(
          'friends',
          {
            'id': _uuid.v4(),
            'name': name,
            'created_at': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
  }

  Txn _txnFromRow(Map<String, Object?> r) {
    return Txn(
      id: r['id'] as String,
      amountPaise: r['amount_paise'] as int,
      direction: r['direction'] == 'credit' ? Direction.credit : Direction.debit,
      occurredAtMs: r['occurred_at'] as int,
      localDate: LocalDate.parse(r['local_date'] as String),
      merchant: r['merchant'] as String,
      categoryId: r['category_id'] as String,
      bucket: r['bucket'] == 'outing' ? Bucket.outing : Bucket.daily,
      outingId: r['outing_id'] as String?,
      note: r['note'] as String,
    );
  }

  Map<String, Object?> _txnToRow(Txn t) => {
        'id': t.id,
        'amount_paise': t.amountPaise,
        'direction': t.direction == Direction.credit ? 'credit' : 'debit',
        'occurred_at': t.occurredAtMs,
        'local_date': t.localDate.ymd,
        'merchant': t.merchant,
        'category_id': t.categoryId,
        'bucket': t.bucket == Bucket.outing ? 'outing' : 'daily',
        'outing_id': t.outingId,
        'note': t.note,
      };

  FriendSplit _splitFromRow(Map<String, Object?> r) {
    return FriendSplit(
      id: r['id'] as String,
      friendName: r['friend_name'] as String,
      amountPaise: r['amount_paise'] as int,
      direction: r['direction'] == 'you_owe' ? SplitDirection.youOwe : SplitDirection.youAreOwed,
      occurredAtMs: r['occurred_at'] as int,
      localDate: LocalDate.parse(r['local_date'] as String),
      note: r['note'] as String,
      isSettled: (r['is_settled'] as int) == 1,
      settledAtMs: r['settled_at'] as int?,
    );
  }

  Future<FixedDeduction> addFixedDeduction({
    required String title,
    required int amountPaise,
    bool isEnabled = true,
  }) async {
    final d = FixedDeduction(
      id: _uuid.v4(),
      title: title.trim(),
      amountPaise: amountPaise,
      isEnabled: isEnabled,
    );

    if (_isInMemory) {
      _webDeductions.add(d);
      return d;
    }

    final db = await _db.db;
    await db.insert('fixed_deductions', _deductionToRow(d));
    return d;
  }

  Future<void> updateFixedDeduction(FixedDeduction d) async {
    if (_isInMemory) {
      final idx = _webDeductions.indexWhere((x) => x.id == d.id);
      if (idx != -1) _webDeductions[idx] = d;
      return;
    }

    final db = await _db.db;
    await db.update('fixed_deductions', _deductionToRow(d), where: 'id = ?', whereArgs: [d.id]);
  }

  Future<void> deleteFixedDeduction(String id) async {
    if (_isInMemory) {
      _webDeductions.removeWhere((x) => x.id == id);
      return;
    }

    final db = await _db.db;
    await db.update(
      'fixed_deductions',
      {'deleted_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  FixedDeduction _deductionFromRow(Map<String, Object?> r) {
    return FixedDeduction(
      id: r['id'] as String,
      title: r['title'] as String,
      amountPaise: r['amount_paise'] as int,
      isEnabled: (r['is_enabled'] as int) == 1,
    );
  }

  Map<String, Object?> _deductionToRow(FixedDeduction d) => {
        'id': d.id,
        'title': d.title,
        'amount_paise': d.amountPaise,
        'is_enabled': d.isEnabled ? 1 : 0,
      };

  Map<String, Object?> _splitToRow(FriendSplit s) => {
        'id': s.id,
        'friend_name': s.friendName,
        'amount_paise': s.amountPaise,
        'direction': s.direction == SplitDirection.youOwe ? 'you_owe' : 'you_are_owed',
        'occurred_at': s.occurredAtMs,
        'local_date': s.localDate.ymd,
        'note': s.note,
        'is_settled': s.isSettled ? 1 : 0,
        'settled_at': s.settledAtMs,
      };

  Future<bool> isEmailMessageProcessed(String messageId) async {
    if (messageId.isEmpty) return false;
    if (_isInMemory) {
      return _webPendingInbox.any((p) => p.messageId == messageId);
    }
    final db = await _db.db;
    final res = await db.query(
      'pending_inbox',
      where: 'message_id = ?',
      whereArgs: [messageId],
      limit: 1,
    );
    return res.isNotEmpty;
  }

  Future<String?> getMerchantCategory(String merchant) async {
    final clean = merchant.trim().toLowerCase();
    if (clean.isEmpty) return null;
    if (_isInMemory) {
      return _webMerchantMemory[clean];
    }
    final db = await _db.db;
    final res = await db.query(
      'merchant_memory',
      columns: ['category_id'],
      where: 'merchant_clean = ?',
      whereArgs: [clean],
      limit: 1,
    );
    if (res.isNotEmpty) {
      return res.first['category_id'] as String?;
    }
    return null;
  }

  Future<void> recordMerchantCategory(String merchant, String categoryId) async {
    final clean = merchant.trim().toLowerCase();
    if (clean.isEmpty || categoryId.isEmpty) return;
    if (_isInMemory) {
      _webMerchantMemory[clean] = categoryId;
      return;
    }
    final db = await _db.db;
    await db.insert(
      'merchant_memory',
      {
        'merchant_clean': clean,
        'category_id': categoryId,
        'last_used_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getMerchantAlias(String rawMerchant) async {
    final clean = rawMerchant.trim().toLowerCase();
    if (clean.isEmpty || isGenericMerchant(clean)) return null;
    if (_isInMemory) {
      if (_webMerchantAliases.containsKey(clean)) return _webMerchantAliases[clean];
      for (final e in _webMerchantAliases.entries) {
        if (!isGenericMerchant(e.key) &&
            (clean == e.key ||
                (e.key.length >= 4 && clean.contains(e.key)) ||
                (clean.length >= 4 && e.key.contains(clean)))) {
          return e.value;
        }
      }
      return null;
    }
    final db = await _db.db;
    // Fast path: Exact match on primary key indexed column
    final direct = await db.query(
      'merchant_aliases',
      columns: ['display_name'],
      where: 'raw_merchant_clean = ?',
      whereArgs: [clean],
      limit: 1,
    );
    if (direct.isNotEmpty) {
      return direct.first['display_name'] as String?;
    }

    final res = await db.query(
      'merchant_aliases',
      columns: ['display_name', 'raw_merchant_clean'],
      orderBy: 'last_used_at DESC',
      limit: 100,
    );
    for (final r in res) {
      final key = r['raw_merchant_clean'] as String? ?? '';
      final val = r['display_name'] as String? ?? '';
      if (key.length >= 4 && !isGenericMerchant(key)) {
        if (clean.contains(key) || (clean.length >= 4 && key.contains(clean))) {
          return val;
        }
      }
    }
    return null;
  }

  Future<void> saveMerchantAlias(String rawMerchant, String displayName) async {
    final cleanRaw = rawMerchant.trim().toLowerCase();
    final cleanDisplay = displayName.trim();
    if (cleanRaw.isEmpty || cleanDisplay.isEmpty || cleanRaw == cleanDisplay.toLowerCase()) return;
    if (isGenericMerchant(cleanRaw)) return; // Never learn an alias for a generic fallback!

    if (_isInMemory) {
      _webMerchantAliases[cleanRaw] = cleanDisplay;
      return;
    }
    final db = await _db.db;
    await db.insert(
      'merchant_aliases',
      {
        'raw_merchant_clean': cleanRaw,
        'display_name': cleanDisplay,
        'last_used_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<PendingTransaction>> addPendingTransactions(List<PendingTransaction> txns) async {
    if (txns.isEmpty) return const [];
    if (_isInMemory) {
      final inserted = <PendingTransaction>[];
      for (final t in txns) {
        if (t.messageId != null && _webPendingInbox.any((p) => p.messageId == t.messageId)) {
          continue;
        }
        final alias = await getMerchantAlias(t.merchant);
        final effectiveMerchant = alias ?? t.merchant;

        var suggested = t.suggestedCategoryId;
        if (suggested == null || suggested.isEmpty) {
          suggested = await getMerchantCategory(effectiveMerchant) ?? await getMerchantCategory(t.merchant);
        }
        final toAdd = t.copyWith(
          id: t.id.isEmpty ? _uuid.v4() : t.id,
          merchant: effectiveMerchant,
          suggestedCategoryId: suggested,
        );
        _webPendingInbox.add(toAdd);
        inserted.add(toAdd);
      }
      return inserted;
    }

    final db = await _db.db;
    final inserted = <PendingTransaction>[];
    await db.transaction((txn) async {
      for (final t in txns) {
        if (t.messageId != null) {
          final existing = await txn.query(
            'pending_inbox',
            where: 'message_id = ?',
            whereArgs: [t.messageId],
            limit: 1,
          );
          if (existing.isNotEmpty) continue;
        }

        final rawClean = t.merchant.trim().toLowerCase();
        String? alias;
        if (rawClean.isNotEmpty) {
          final aliasRes = await txn.query(
            'merchant_aliases',
            columns: ['display_name'],
            where: 'raw_merchant_clean = ?',
            whereArgs: [rawClean],
            limit: 1,
          );
          if (aliasRes.isNotEmpty) {
            alias = aliasRes.first['display_name'] as String?;
          }
        }
        final effectiveMerchant = alias ?? t.merchant;

        var suggested = t.suggestedCategoryId;
        if (suggested == null || suggested.isEmpty) {
          final effClean = effectiveMerchant.trim().toLowerCase();
          if (effClean.isNotEmpty) {
            final catRes = await txn.query(
              'merchant_memory',
              columns: ['category_id'],
              where: 'merchant_clean = ?',
              whereArgs: [effClean],
              limit: 1,
            );
            if (catRes.isNotEmpty) {
              suggested = catRes.first['category_id'] as String?;
            }
          }
          if ((suggested == null || suggested.isEmpty) &&
              rawClean.isNotEmpty &&
              rawClean != effClean) {
            final rawCatRes = await txn.query(
              'merchant_memory',
              columns: ['category_id'],
              where: 'merchant_clean = ?',
              whereArgs: [rawClean],
              limit: 1,
            );
            if (rawCatRes.isNotEmpty) {
              suggested = rawCatRes.first['category_id'] as String?;
            }
          }
        }
        final toAdd = t.copyWith(
          id: t.id.isEmpty ? _uuid.v4() : t.id,
          merchant: effectiveMerchant,
          suggestedCategoryId: suggested,
        );

        await txn.insert('pending_inbox', _pendingToRow(toAdd), conflictAlgorithm: ConflictAlgorithm.ignore);
        inserted.add(toAdd);
      }
    });
    return inserted;
  }

  Future<Txn> approvePendingTransaction(
    PendingTransaction pending, {
    required String categoryId,
    Bucket bucket = Bucket.daily,
    String? outingId,
    String? note,
    String? merchant,
  }) async {
    final effectiveMerchant = (merchant != null && merchant.trim().isNotEmpty)
        ? merchant.trim()
        : pending.merchant;

    final txn = await addTxn(
      direction: pending.direction,
      amountPaise: pending.amountPaise,
      localDate: pending.localDate,
      merchant: effectiveMerchant,
      categoryId: categoryId,
      bucket: bucket,
      outingId: outingId,
      note: note ?? (pending.rawSource.isNotEmpty ? 'Slice Auto-Sync' : ''),
    );

    await recordMerchantCategory(pending.merchant, categoryId);
    if (effectiveMerchant.isNotEmpty && effectiveMerchant.toLowerCase() != pending.merchant.toLowerCase()) {
      await saveMerchantAlias(pending.merchant, effectiveMerchant);
      await recordMerchantCategory(effectiveMerchant, categoryId);
    }

    if (_isInMemory) {
      final idx = _webPendingInbox.indexWhere((p) => p.id == pending.id);
      if (idx != -1) {
        _webPendingInbox[idx] = _webPendingInbox[idx].copyWith(status: InboxStatus.approved);
      }
      return txn;
    }

    final db = await _db.db;
    await db.update(
      'pending_inbox',
      {'status': 'approved'},
      where: 'id = ?',
      whereArgs: [pending.id],
    );
    return txn;
  }

  Future<void> dismissPendingTransaction(String id) async {
    if (_isInMemory) {
      final idx = _webPendingInbox.indexWhere((p) => p.id == id);
      if (idx != -1) {
        _webPendingInbox[idx] = _webPendingInbox[idx].copyWith(status: InboxStatus.dismissed);
      }
      return;
    }

    final db = await _db.db;
    await db.update(
      'pending_inbox',
      {'status': 'dismissed'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> clearPendingInbox() async {
    if (_isInMemory) {
      _webPendingInbox.removeWhere((p) => p.status == InboxStatus.pending);
      return;
    }

    final db = await _db.db;
    await db.delete(
      'pending_inbox',
      where: 'status = ?',
      whereArgs: ['pending'],
    );
  }

  /// Directly imports parsed bank statement transactions into [txns] on their exact
  /// statement dates without routing them through the Pending Inbox review queue.
  /// Tracks a deduplication marker per statement row so re-uploading overlapping PDFs
  /// never creates duplicate spends.
  Future<PdfImportSummary> importBankStatementTransactions(
    List<PdfStatementTxn> items, {
    bool includeCredits = true,
    PdfCreditBehavior creditBehavior = PdfCreditBehavior.refund,
  }) async {
    final targets = includeCredits
        ? items
        : items.where((i) => i.isDebit).toList();
    if (targets.isEmpty) {
      return const PdfImportSummary(
        importedCount: 0,
        skippedDuplicateCount: 0,
        importedTxns: [],
      );
    }

    if (_isInMemory) {
      final validCatIds = _webCategories.map((c) => c.id).toSet();
      final imported = <Txn>[];
      var skipped = 0;

      for (final item in targets) {
        final msgId = 'pdf-${item.fingerprint}';
        if (_webPendingInbox.any((p) => p.messageId == msgId)) {
          skipped++;
          continue;
        }

        final alias = await getMerchantAlias(item.merchant);
        final effectiveMerchant = (alias != null && alias.trim().isNotEmpty)
            ? alias.trim()
            : item.merchant.trim();

        String catId;
        if (!item.isDebit && creditBehavior == PdfCreditBehavior.topUp) {
          catId = validCatIds.contains('income') ? 'income' : 'misc';
        } else {
          catId = await getMerchantCategory(effectiveMerchant) ??
              await getMerchantCategory(item.merchant) ??
              item.suggestedCategoryId;
          if (!validCatIds.contains(catId)) {
            catId = validCatIds.contains('misc') ? 'misc' : _webCategories.first.id;
          }
        }

        final txnObj = Txn(
          id: _uuid.v4(),
          amountPaise: item.amountPaise,
          direction: item.isDebit ? Direction.debit : Direction.credit,
          occurredAtMs: item.occurredAt.millisecondsSinceEpoch,
          localDate: item.localDate,
          merchant: effectiveMerchant,
          categoryId: catId,
          bucket: Bucket.daily,
          note: item.note.trim(),
        );
        _webTxns.insert(0, txnObj);
        _webPendingInbox.add(
          PendingTransaction(
            id: txnObj.id,
            amountPaise: item.amountPaise,
            direction: txnObj.direction,
            occurredAtMs: txnObj.occurredAtMs,
            localDate: item.localDate,
            merchant: effectiveMerchant,
            suggestedCategoryId: catId,
            rawSource: 'pdf_statement',
            messageId: msgId,
            status: InboxStatus.approved,
          ),
        );
        imported.add(txnObj);
      }

      return PdfImportSummary(
        importedCount: imported.length,
        skippedDuplicateCount: skipped,
        importedTxns: imported,
      );
    }

    final db = await _db.db;
    final imported = <Txn>[];
    var skipped = 0;

    await db.transaction((txn) async {
      final catRows = await txn.query('categories', columns: ['id']);
      final validCatIds = catRows.map((r) => r['id'] as String).toSet();

      for (final item in targets) {
        final msgId = 'pdf-${item.fingerprint}';
        final existing = await txn.query(
          'pending_inbox',
          columns: ['id'],
          where: 'message_id = ?',
          whereArgs: [msgId],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          skipped++;
          continue;
        }

        final rawClean = item.merchant.trim().toLowerCase();
        String? alias;
        if (rawClean.isNotEmpty) {
          final aliasRes = await txn.query(
            'merchant_aliases',
            columns: ['display_name'],
            where: 'raw_merchant_clean = ?',
            whereArgs: [rawClean],
            limit: 1,
          );
          if (aliasRes.isNotEmpty) {
            alias = aliasRes.first['display_name'] as String?;
          }
        }
        final effectiveMerchant = (alias != null && alias.trim().isNotEmpty)
            ? alias.trim()
            : item.merchant.trim();

        String resolvedCatId;
        if (!item.isDebit && creditBehavior == PdfCreditBehavior.topUp) {
          resolvedCatId = validCatIds.contains('income') ? 'income' : 'misc';
        } else {
          String? catId;
          final effClean = effectiveMerchant.toLowerCase();
          if (effClean.isNotEmpty) {
            final catRes = await txn.query(
              'merchant_memory',
              columns: ['category_id'],
              where: 'merchant_clean = ?',
              whereArgs: [effClean],
              limit: 1,
            );
            if (catRes.isNotEmpty) {
              catId = catRes.first['category_id'] as String?;
            }
          }
          if ((catId == null || catId.isEmpty) && rawClean.isNotEmpty && rawClean != effClean) {
            final rawCatRes = await txn.query(
              'merchant_memory',
              columns: ['category_id'],
              where: 'merchant_clean = ?',
              whereArgs: [rawClean],
              limit: 1,
            );
            if (rawCatRes.isNotEmpty) {
              catId = rawCatRes.first['category_id'] as String?;
            }
          }

          resolvedCatId = (catId != null && catId.isNotEmpty)
              ? catId
              : item.suggestedCategoryId;
          if (!validCatIds.contains(resolvedCatId)) {
            resolvedCatId = validCatIds.contains('misc')
                ? 'misc'
                : (validCatIds.isNotEmpty ? validCatIds.first : 'misc');
          }
        }

        final txnObj = Txn(
          id: _uuid.v4(),
          amountPaise: item.amountPaise,
          direction: item.isDebit ? Direction.debit : Direction.credit,
          occurredAtMs: item.occurredAt.millisecondsSinceEpoch,
          localDate: item.localDate,
          merchant: effectiveMerchant,
          categoryId: resolvedCatId,
          bucket: Bucket.daily,
          note: item.note.trim(),
        );
        await txn.insert('txns', _txnToRow(txnObj));

        final marker = PendingTransaction(
          id: txnObj.id,
          amountPaise: item.amountPaise,
          direction: txnObj.direction,
          occurredAtMs: txnObj.occurredAtMs,
          localDate: item.localDate,
          merchant: effectiveMerchant,
          suggestedCategoryId: resolvedCatId,
          rawSource: 'pdf_statement',
          messageId: msgId,
          status: InboxStatus.approved,
        );
        await txn.insert(
          'pending_inbox',
          _pendingToRow(marker),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );

        imported.add(txnObj);
      }
    });

    return PdfImportSummary(
      importedCount: imported.length,
      skippedDuplicateCount: skipped,
      importedTxns: imported,
    );
  }

  PendingTransaction _pendingFromRow(Map<String, Object?> r) {
    return PendingTransaction(
      id: r['id'] as String,
      amountPaise: r['amount_paise'] as int,
      direction: r['direction'] == 'credit' ? Direction.credit : Direction.debit,
      occurredAtMs: r['occurred_at'] as int,
      localDate: LocalDate.parse(r['local_date'] as String),
      merchant: r['merchant'] as String,
      suggestedCategoryId: r['suggested_category_id'] as String?,
      rawSource: r['raw_source'] as String,
      messageId: r['message_id'] as String?,
      status: r['status'] == 'approved'
          ? InboxStatus.approved
          : (r['status'] == 'dismissed' ? InboxStatus.dismissed : InboxStatus.pending),
    );
  }

  Map<String, Object?> _pendingToRow(PendingTransaction p) => {
        'id': p.id,
        'amount_paise': p.amountPaise,
        'direction': p.direction == Direction.credit ? 'credit' : 'debit',
        'occurred_at': p.occurredAtMs,
        'local_date': p.localDate.ymd,
        'merchant': p.merchant,
        'suggested_category_id': p.suggestedCategoryId,
        'raw_source': p.rawSource,
        'message_id': p.messageId,
        'status': p.status.name,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      };
}

