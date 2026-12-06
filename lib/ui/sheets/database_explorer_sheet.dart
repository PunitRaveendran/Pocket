import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../l10n/copy.dart';
import '../../state/ledger.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/hairline.dart';
import 'spend_sheet.dart';

enum _DbFilter { all, pdfOnly, debits, credits, daily, outings }

Future<void> showDatabaseExplorerSheet(
  BuildContext context, {
  bool initialPdfFilter = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DatabaseExplorerSheet(initialPdfFilter: initialPdfFilter),
  );
}

class DatabaseExplorerSheet extends ConsumerStatefulWidget {
  const DatabaseExplorerSheet({super.key, this.initialPdfFilter = false});

  final bool initialPdfFilter;

  @override
  ConsumerState<DatabaseExplorerSheet> createState() =>
      _DatabaseExplorerSheetState();
}

class _DatabaseExplorerSheetState extends ConsumerState<DatabaseExplorerSheet> {
  final TextEditingController _searchController = TextEditingController();
  late _DbFilter _filter;
  bool _showTablesTab = false;
  Set<String> _pdfTxnIds = const {};
  Map<String, int> _tableCounts = const {};
  int _dbSizeBytes = 0;
  bool _loadingMeta = true;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialPdfFilter ? _DbFilter.pdfOnly : _DbFilter.all;
    _refreshMetadata();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshMetadata() async {
    final notifier = ref.read(ledgerProvider.notifier);
    final results = await Future.wait([
      notifier.getPdfImportedTxnIds(),
      notifier.getDatabaseTableSummary(),
      notifier.getStorageSizeBytes(),
    ]);
    if (!mounted) return;
    setState(() {
      _pdfTxnIds = results[0] as Set<String>;
      _tableCounts = results[1] as Map<String, int>;
      _dbSizeBytes = results[2] as int;
      _loadingMeta = false;
    });
  }

  Future<void> _deleteSingle(Txn txn, PaperTokens t, String catName) async {
    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref.read(ledgerProvider.notifier).deleteTxn(txn.id);
    await _refreshMetadata();
    if (!mounted) return;
    messenger?.clearSnackBars();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'Removed ${txn.merchant.isNotEmpty ? txn.merchant : catName} (${Money.formatPaise(txn.amountPaise)})',
        ),
        action: SnackBarAction(
          label: 'UNDO',
          textColor: t.accent,
          onPressed: () async {
            await ref.read(ledgerProvider.notifier).restoreTxn(txn);
            if (mounted) await _refreshMetadata();
          },
        ),
      ),
    );
  }

  Future<void> _clearAllPdfImports(PaperTokens t) async {
    final count = _pdfTxnIds.length;
    final markerCount = _tableCounts['PDF import markers'] ?? 0;
    if (count == 0 && markerCount == 0) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove All PDF Imports?', style: TypeScale.heading(t.ink)),
        content: Text(
          'Deletes $count PDF-imported transaction${count == 1 ? '' : 's'} from your ledger and clears $markerCount import marker${markerCount == 1 ? '' : 's'} so you can re-import anytime.',
          style: TypeScale.body(t.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(Copy.cancel, style: TypeScale.body(t.inkSoft)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Remove All', style: TypeScale.body(t.over)),
          ),
        ],
      ),
    );

    if (ok == true && mounted) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final removed =
          await ref.read(ledgerProvider.notifier).clearPdfImportedTransactions();
      await _refreshMetadata();
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Removed $removed PDF-imported transaction${removed == 1 ? '' : 's'} and cleared import markers.',
          ),
        ),
      );
    }
  }

  Future<void> _deleteFiltered(List<Txn> items, PaperTokens t) async {
    if (items.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete ${items.length} Transactions?',
          style: TypeScale.heading(t.ink),
        ),
        content: Text(
          'This removes all ${items.length} currently shown transactions from your ledger (and clears any PDF import markers for them).',
          style: TypeScale.body(t.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(Copy.cancel, style: TypeScale.body(t.inkSoft)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete ${items.length}', style: TypeScale.body(t.over)),
          ),
        ],
      ),
    );

    if (ok == true && mounted) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      await ref
          .read(ledgerProvider.notifier)
          .deleteTransactionsByIds(items.map((e) => e.id).toList());
      await _refreshMetadata();
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(content: Text('Removed ${items.length} transactions.')),
      );
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '< 50 KB';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final ledger = ref.watch(ledgerProvider).valueOrNull;
    final allTxns = List<Txn>.from(ledger?.transactions ?? const <Txn>[])
      ..sort((a, b) {
        final d = b.localDate.compareTo(a.localDate);
        if (d != 0) return d;
        return b.occurredAtMs.compareTo(a.occurredAtMs);
      });

    final q = _searchController.text.trim().toLowerCase();
    final filtered = allTxns.where((txn) {
      switch (_filter) {
        case _DbFilter.all:
          break;
        case _DbFilter.pdfOnly:
          final isPdf = _pdfTxnIds.contains(txn.id) ||
              txn.note.toLowerCase() == 'bank statement';
          if (!isPdf) return false;
        case _DbFilter.debits:
          if (txn.direction != Direction.debit) return false;
        case _DbFilter.credits:
          if (txn.direction != Direction.credit) return false;
        case _DbFilter.daily:
          if (txn.bucket != Bucket.daily) return false;
        case _DbFilter.outings:
          if (txn.bucket != Bucket.outing) return false;
      }

      if (q.isEmpty) return true;
      final catName = ledger?.categoryById(txn.categoryId)?.name.toLowerCase() ?? '';
      return txn.merchant.toLowerCase().contains(q) ||
          txn.note.toLowerCase().contains(q) ||
          txn.localDate.ymd.contains(q) ||
          catName.contains(q);
    }).toList();

    final debitTotal = filtered
        .where((e) => e.direction == Direction.debit)
        .fold<int>(0, (s, e) => s + e.amountPaise);
    final creditTotal = filtered
        .where((e) => e.direction == Direction.credit)
        .fold<int>(0, (s, e) => s + e.amountPaise);

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: t.card,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(Space.cardRadius)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: t.rule,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.margin,
                vertical: Space.x2,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: t.accentTint,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.storage_rounded, size: 20, color: t.accent),
                  ),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Local Database',
                          style: TypeScale.title(t.ink).copyWith(fontSize: 18),
                        ),
                        Text(
                          '${allTxns.length} stored transactions · ${_formatBytes(_dbSizeBytes)}',
                          style: TypeScale.caption(t.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.refresh_rounded, color: t.inkSoft),
                    tooltip: 'Refresh',
                    onPressed: _refreshMetadata,
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: t.inkSoft),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.margin,
                0,
                Space.margin,
                Space.x2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _tabPill(
                      t,
                      label: 'Transactions (${allTxns.length})',
                      selected: !_showTablesTab,
                      onTap: () => setState(() => _showTablesTab = false),
                    ),
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: _tabPill(
                      t,
                      label: 'Tables (${_tableCounts.length})',
                      selected: _showTablesTab,
                      onTap: () => setState(() => _showTablesTab = true),
                    ),
                  ),
                ],
              ),
            ),
            const Hairline(),
            if (_showTablesTab)
              Expanded(child: _buildTablesView(t))
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.margin,
                  Space.x3,
                  Space.margin,
                  Space.x2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      style: TypeScale.body(t.ink).copyWith(fontSize: 14),
                      cursorColor: t.accent,
                      decoration: InputDecoration(
                        hintText: 'Search merchant, note, category, or YYYY-MM',
                        hintStyle: TypeScale.caption(t.inkSoft),
                        isDense: true,
                        prefixIcon:
                            Icon(Icons.search_rounded, size: 18, color: t.inkSoft),
                        suffixIcon: q.isNotEmpty
                            ? IconButton(
                                icon: Icon(Icons.clear_rounded,
                                    size: 16, color: t.inkSoft),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: t.paper,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(Space.controlRadius),
                          borderSide: BorderSide(color: t.rule),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(Space.controlRadius),
                          borderSide: BorderSide(color: t.rule),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(Space.controlRadius),
                          borderSide: BorderSide(color: t.accent),
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.x2),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in const [
                            (_DbFilter.all, 'All'),
                            (_DbFilter.pdfOnly, 'PDF Imports'),
                            (_DbFilter.debits, 'Debits'),
                            (_DbFilter.credits, 'Credits'),
                            (_DbFilter.daily, 'Daily'),
                            (_DbFilter.outings, 'Outings'),
                          ]) ...[
                            ChoiceChip(
                              label: Text(entry.$2),
                              selected: _filter == entry.$1,
                              selectedColor: t.accentTint,
                              backgroundColor: t.paper,
                              labelStyle: TypeScale.caption(
                                _filter == entry.$1 ? t.accent : t.ink,
                              ).copyWith(fontWeight: FontWeight.w600),
                              side: BorderSide(
                                color: _filter == entry.$1 ? t.accent : t.rule,
                              ),
                              onSelected: (_) =>
                                  setState(() => _filter = entry.$1),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${filtered.length} shown · Out ${Money.formatPaise(debitTotal)} · In ${Money.formatPaise(creditTotal)}',
                            style: TypeScale.caption(t.inkSoft),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (_pdfTxnIds.isNotEmpty ||
                            (_tableCounts['PDF import markers'] ?? 0) > 0)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: t.over,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _clearAllPdfImports(t),
                            icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                            label: const Text('Clear PDF Imports'),
                          )
                        else if (filtered.isNotEmpty && _filter != _DbFilter.all)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: t.over,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _deleteFiltered(filtered, t),
                            icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                            label: Text('Delete ${filtered.length}'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Hairline(),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(Space.x6),
                          child: Text(
                            allTxns.isEmpty
                                ? 'No transactions stored in local database yet.'
                                : 'No transactions match this filter.',
                            style: TypeScale.body(t.inkSoft),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Hairline(indent: 16),
                        itemBuilder: (ctx, i) {
                          final txn = filtered[i];
                          final cat = ledger?.categoryById(txn.categoryId);
                          final catName = cat?.name ?? Copy.misc;
                          final isPdf = _pdfTxnIds.contains(txn.id) ||
                              txn.note.toLowerCase() == 'bank statement';
                          final dateStr = DateFormat('d MMM yyyy')
                              .format(txn.localDate.dateTime);
                          final isCredit = txn.direction == Direction.credit;

                          return Material(
                            color: t.card,
                            child: InkWell(
                              onTap: () async {
                                await showSpendSheet(
                                  context,
                                  editing: txn,
                                  initialDate: txn.localDate,
                                );
                                if (mounted) await _refreshMetadata();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: Space.margin,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  txn.displayTitle(catName),
                                                  style: TypeScale.body(t.ink)
                                                      .copyWith(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (isPdf) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 5,
                                                          vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: t.accentTint,
                                                    borderRadius:
                                                        BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    'PDF',
                                                    style: TypeScale.caption(
                                                            t.accent)
                                                        .copyWith(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            [
                                              dateStr,
                                              catName,
                                              if (txn.bucket == Bucket.outing)
                                                'Outing',
                                              if (txn.note.trim().isNotEmpty)
                                                txn.note.trim(),
                                            ].join(' · '),
                                            style: TypeScale.caption(t.inkSoft)
                                                .copyWith(fontSize: 12),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      Money.formatPaise(
                                        txn.amountPaise,
                                        withSign: isCredit,
                                      ),
                                      style: TypeScale.money(
                                        isCredit ? t.accent : t.ink,
                                        size: 14,
                                      ),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 19,
                                        color: t.over,
                                      ),
                                      tooltip: 'Delete transaction',
                                      onPressed: () =>
                                          _deleteSingle(txn, t, catName),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tabPill(
    PaperTokens t, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? t.accentTint : t.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Space.controlRadius),
        side: BorderSide(color: selected ? t.accent : t.rule),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Text(
              label,
              style: TypeScale.caption(selected ? t.accent : t.ink).copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTablesView(PaperTokens t) {
    if (_loadingMeta) {
      return const Center(child: CircularProgressIndicator());
    }
    final entries = _tableCounts.entries.toList();
    return ListView(
      padding: const EdgeInsets.all(Space.margin),
      children: [
        Text(
          'SQLite Database Summary (pocket.db)',
          style: TypeScale.heading(t.ink).copyWith(fontSize: 15),
        ),
        const SizedBox(height: 4),
        Text(
          'Footprint on device: ${_formatBytes(_dbSizeBytes)}',
          style: TypeScale.caption(t.inkSoft),
        ),
        const SizedBox(height: Space.x3),
        Material(
          color: t.paper,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Space.controlRadius),
            side: BorderSide(color: t.rule),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(entries[i].key, style: TypeScale.body(t.ink)),
                      Text(
                        '${entries[i].value}',
                        style: TypeScale.money(t.accent, size: 14).copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < entries.length - 1) const Hairline(),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.x4),
        if (_pdfTxnIds.isNotEmpty ||
            (_tableCounts['PDF import markers'] ?? 0) > 0)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: t.over,
              side: BorderSide(color: t.over.withValues(alpha: 0.6)),
            ),
            onPressed: () => _clearAllPdfImports(t),
            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
            label: const Text('Clear All PDF Imports & Reset Markers'),
          ),
      ],
    );
  }
}
