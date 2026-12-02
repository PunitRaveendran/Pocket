import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/export.dart';
import '../../core/money.dart';
import '../../core/pdf_export.dart';
import '../../data/models.dart';
import '../../domain/trip_splitter.dart';
import '../../state/ledger.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/hairline.dart';
import 'export_picker_sheet.dart';

Future<void> showTripSplitSheet(
  BuildContext context, {
  String initialTripName = 'Trip Split',
  List<Txn> seedExpenses = const [],
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => TripSplitSheet(
      initialTripName: initialTripName,
      seedExpenses: seedExpenses,
    ),
  );
}

class TripSplitSheet extends ConsumerStatefulWidget {
  const TripSplitSheet({
    super.key,
    this.initialTripName = 'Trip Split',
    this.seedExpenses = const [],
  });

  final String initialTripName;
  final List<Txn> seedExpenses;

  @override
  ConsumerState<TripSplitSheet> createState() => _TripSplitSheetState();
}

class _TripSplitSheetState extends ConsumerState<TripSplitSheet> {
  late final TextEditingController _tripNameController;
  final TextEditingController _newPersonController = TextEditingController();
  final TextEditingController _itemTitleController = TextEditingController();
  final TextEditingController _itemAmountController = TextEditingController();

  final List<String> _participants = ['You'];
  late final List<TripExpense> _expenses;
  String _paidBy = 'You';
  final Set<String> _splitAmong = {'You'};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tripNameController = TextEditingController(text: widget.initialTripName);
    _expenses = widget.seedExpenses.map((t) {
      final label = t.note.trim().isNotEmpty
          ? t.note.trim()
          : (t.merchant.trim().isNotEmpty ? t.merchant.trim() : 'Trip expense');
      return TripExpense(
        id: t.id,
        title: label,
        paidBy: 'You',
        amountPaise: t.amountPaise,
        splitAmong: const [],
        occurredAtMs: t.occurredAtMs,
      );
    }).toList();
  }

  @override
  void dispose() {
    _tripNameController.dispose();
    _newPersonController.dispose();
    _itemTitleController.dispose();
    _itemAmountController.dispose();
    super.dispose();
  }

  void _addParticipant(String rawName) {
    final name = rawName.trim();
    if (name.isEmpty) return;
    if (_participants.any((p) => p.toLowerCase() == name.toLowerCase())) return;
    setState(() {
      _participants.add(name);
      _splitAmong.add(name);
      _newPersonController.clear();
    });
  }

  void _removeParticipant(String name) {
    if (name == 'You' || _participants.length <= 1) return;
    setState(() {
      _participants.remove(name);
      _splitAmong.remove(name);
      if (_paidBy == name) _paidBy = 'You';
    });
  }

  void _addExpense() {
    final paise = Money.parseRupeesToPaise(_itemAmountController.text.trim());
    if (paise <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid expense amount')),
      );
      return;
    }
    final targets = _splitAmong.isEmpty ? List<String>.from(_participants) : _splitAmong.toList();
    final title = _itemTitleController.text.trim().isNotEmpty
        ? _itemTitleController.text.trim()
        : 'Expense ${_expenses.length + 1}';

    setState(() {
      _expenses.add(TripExpense(
        id: 'exp_${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        paidBy: _paidBy,
        amountPaise: paise,
        splitAmong: targets,
        occurredAtMs: DateTime.now().millisecondsSinceEpoch,
      ));
      _itemTitleController.clear();
      _itemAmountController.clear();
    });
    HapticFeedback.lightImpact();
  }

  String _tripName() => _tripNameController.text.trim().isNotEmpty ? _tripNameController.text.trim() : 'Trip Split';

  List<TripExpense> _resolvedExpenses() {
    // Expand empty splitAmong to current participants for clean exports & calculations
    return _expenses
        .map((e) => TripExpense(
              id: e.id,
              title: e.title,
              paidBy: e.paidBy,
              amountPaise: e.amountPaise,
              splitAmong: e.splitAmong.isEmpty ? List<String>.from(_participants) : e.splitAmong,
              occurredAtMs: e.occurredAtMs,
              note: e.note,
            ))
        .toList();
  }

  Future<void> _saveMySplitsToPocket(TripSettlementSummary summary) async {
    final myTransfers = summary.transfers.where(
      (tr) => tr.from.toLowerCase() == 'you' || tr.to.toLowerCase() == 'you',
    );
    if (myTransfers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No pending balances involving "You" to save.')),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final today = LocalDate.today();
      final trip = _tripName();
      var count = 0;
      for (final tr in myTransfers) {
        if (tr.to.toLowerCase() == 'you') {
          await ref.read(ledgerProvider.notifier).addFriendSplit(
                friendName: tr.from,
                amountPaise: tr.amountPaise,
                direction: SplitDirection.youAreOwed,
                date: today,
                note: '$trip settlement',
              );
          count++;
        } else if (tr.from.toLowerCase() == 'you') {
          await ref.read(ledgerProvider.notifier).addFriendSplit(
                friendName: tr.to,
                amountPaise: tr.amountPaise,
                direction: SplitDirection.youOwe,
                date: today,
                note: '$trip settlement',
              );
          count++;
        }
      }
      HapticFeedback.mediumImpact();
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved $count trip settlement IOU${count == 1 ? '' : 's'} to Splits!')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _copyWhatsAppSummary(TripSettlementSummary summary) {
    final buf = StringBuffer();
    buf.writeln('*${_tripName()} — Who Owes Whom*');
    buf.writeln('Total Spend: ${Money.formatPaise(summary.totalExpensePaise)}');
    buf.writeln('');
    if (summary.transfers.isEmpty) {
      buf.writeln('Everyone is settled up!');
    } else {
      buf.writeln('Settlements:');
      for (final tr in summary.transfers) {
        buf.writeln('• ${tr.from} pays ${tr.to}: ${Money.formatPaise(tr.amountPaise)}');
      }
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied Who-Owes-Whom summary to clipboard!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final ledger = ref.watch(ledgerProvider).valueOrNull;
    final friendSuggestions = (ledger?.allFriendSuggestions ?? const [])
        .where((f) => !_participants.any((p) => p.toLowerCase() == f.toLowerCase()))
        .toList();

    final resolvedExpenses = _resolvedExpenses();
    final summary = TripSplitEngine.settle(
      participants: _participants,
      expenses: resolvedExpenses,
    );

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      decoration: BoxDecoration(
        color: t.paper,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: t.rule, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.margin, Space.x3, Space.margin, Space.x2),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Trip Group Split', style: TypeScale.title(t.ink)),
                          Text(
                            'Log who paid what and see exact "Who Owes Whom" transfers.',
                            style: TypeScale.caption(t.inkSoft),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: t.inkSoft),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Hairline(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(Space.margin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Trip Name
                      TextField(
                        controller: _tripNameController,
                        style: TypeScale.body(t.ink).copyWith(fontWeight: FontWeight.w600),
                        decoration: InputDecoration(
                          labelText: 'Trip / Session Name',
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Space.controlRadius)),
                        ),
                      ),
                      const SizedBox(height: Space.x4),

                      // Participants Section
                      Text('1. Participants (${_participants.length})',
                          style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final p in _participants)
                            Chip(
                              label: Text(p, style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w600)),
                              backgroundColor: p == 'You' ? t.accentTint : t.card,
                              side: BorderSide(color: p == 'You' ? t.accent : t.rule),
                              deleteIcon: p == 'You' ? null : const Icon(Icons.close, size: 14),
                              onDeleted: p == 'You' ? null : () => _removeParticipant(p),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _newPersonController,
                              style: TypeScale.body(t.ink),
                              decoration: InputDecoration(
                                hintText: 'Add friend name (e.g. Easwardev)',
                                isDense: true,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Space.controlRadius)),
                              ),
                              onSubmitted: _addParticipant,
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: t.ink),
                            onPressed: () => _addParticipant(_newPersonController.text),
                            child: Text('Add', style: TypeScale.caption(t.paper).copyWith(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                      if (friendSuggestions.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final f in friendSuggestions)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ActionChip(
                                    label: Text('+ $f', style: TypeScale.caption(t.ink)),
                                    backgroundColor: t.card,
                                    onPressed: () => _addParticipant(f),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.x5),

                      // Add Expense Card
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.card,
                          border: Border.all(color: t.rule),
                          borderRadius: BorderRadius.circular(Space.cardRadius),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('2. Add Expense',
                                style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _itemTitleController,
                                    style: TypeScale.body(t.ink),
                                    decoration: InputDecoration(
                                      labelText: 'What for?',
                                      hintText: 'e.g. Petrol, Auto, Dinner',
                                      isDense: true,
                                      border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(Space.controlRadius)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _itemAmountController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: TypeScale.body(t.ink).copyWith(fontWeight: FontWeight.w700),
                                    decoration: InputDecoration(
                                      labelText: 'Amount',
                                      prefixText: '₹ ',
                                      isDense: true,
                                      border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(Space.controlRadius)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text('Paid by:', style: TypeScale.caption(t.inkSoft)),
                            const SizedBox(height: 4),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final p in _participants)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ChoiceChip(
                                        label: Text(p),
                                        selected: _paidBy == p,
                                        selectedColor: t.accentTint,
                                        onSelected: (_) => setState(() => _paidBy = p),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text('Split among:', style: TypeScale.caption(t.inkSoft)),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (final p in _participants)
                                  FilterChip(
                                    label: Text(p, style: TypeScale.caption(t.ink)),
                                    selected: _splitAmong.contains(p),
                                    selectedColor: t.accentTint,
                                    onSelected: (sel) {
                                      setState(() {
                                        if (sel) {
                                          _splitAmong.add(p);
                                        } else if (_splitAmong.length > 1) {
                                          _splitAmong.remove(p);
                                        }
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: t.accent),
                              onPressed: _addExpense,
                              icon: const Icon(Icons.add, size: 18, color: Colors.white),
                              label: Text('Add Expense to Trip',
                                  style: TypeScale.body(Colors.white).copyWith(fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.x4),

                      // Expenses List
                      if (resolvedExpenses.isNotEmpty) ...[
                        Text(
                          'Trip Expenses (${resolvedExpenses.length} · Total ${Money.formatPaise(summary.totalExpensePaise)})',
                          style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: t.card,
                            border: Border.all(color: t.rule),
                            borderRadius: BorderRadius.circular(Space.cardRadius),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < resolvedExpenses.length; i++) ...[
                                if (i > 0) const Hairline(),
                                ListTile(
                                  dense: true,
                                  title: Text(resolvedExpenses[i].title,
                                      style: TypeScale.body(t.ink).copyWith(fontWeight: FontWeight.w600)),
                                  subtitle: Text(
                                    'Paid by ${resolvedExpenses[i].paidBy} · Split: ${resolvedExpenses[i].splitAmong.join(", ")}',
                                    style: TypeScale.caption(t.inkSoft),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(Money.formatPaise(resolvedExpenses[i].amountPaise),
                                          style: TypeScale.money(t.ink, size: 14)),
                                      IconButton(
                                        icon: Icon(Icons.close, size: 16, color: t.inkSoft),
                                        onPressed: () => setState(() => _expenses.removeAt(i)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: Space.x5),

                        // Results: Who Owes Whom
                        Text('3. Who Owes Whom (Simplified Transfers)',
                            style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: t.accentTint.withValues(alpha: 0.4),
                            border: Border.all(color: t.accent.withValues(alpha: 0.35)),
                            borderRadius: BorderRadius.circular(Space.cardRadius),
                          ),
                          child: summary.transfers.isEmpty
                              ? Text('Everyone is already square — no payments needed.',
                                  style: TypeScale.body(t.inkSoft))
                              : Column(
                                  children: [
                                    for (final tr in summary.transfers)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 4),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: RichText(
                                                text: TextSpan(
                                                  style: TypeScale.body(t.ink),
                                                  children: [
                                                    TextSpan(
                                                        text: tr.from,
                                                        style: TextStyle(fontWeight: FontWeight.w700, color: t.over)),
                                                    const TextSpan(text: '  pays  '),
                                                    TextSpan(
                                                        text: tr.to,
                                                        style:
                                                            TextStyle(fontWeight: FontWeight.w700, color: t.accent)),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            Text(
                                              Money.formatPaise(tr.amountPaise),
                                              style: TypeScale.money(t.ink, size: 15),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                        const SizedBox(height: Space.x3),

                        // Per-Person Breakdown
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: t.card,
                            border: Border.all(color: t.rule),
                            borderRadius: BorderRadius.circular(Space.controlRadius),
                          ),
                          child: Column(
                            children: [
                              for (final b in summary.balances)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(b.name,
                                            style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w600)),
                                      ),
                                      Text(
                                        'Paid ${Money.formatPaise(b.totalPaidPaise)}',
                                        style: TypeScale.caption(t.inkSoft),
                                      ),
                                      const SizedBox(width: 10),
                                      SizedBox(
                                        width: 82,
                                        child: Text(
                                          Money.formatPaise(b.netPaise, withSign: true),
                                          textAlign: TextAlign.right,
                                          style: TypeScale.caption(
                                            b.netPaise > 0 ? t.accent : (b.netPaise < 0 ? t.over : t.inkSoft),
                                          ).copyWith(fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              if (resolvedExpenses.isNotEmpty) ...[
                const Hairline(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.margin, Space.x3, Space.margin, Space.x4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: t.accent),
                        onPressed: _busy ? null : () => _saveMySplitsToPocket(summary),
                        icon: const Icon(Icons.save_alt_rounded, size: 18, color: Colors.white),
                        label: Text('Save My IOUs to Splits Tab',
                            style: TypeScale.body(Colors.white).copyWith(fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      setState(() => _busy = true);
                                      try {
                                        final res = await SummaryPdfExporter.saveTripSettlementPdf(
                                          tripName: _tripName(),
                                          expenses: resolvedExpenses,
                                          summary: summary,
                                        );
                                        if (context.mounted) showExportSavedSnackBar(context, res);
                                      } finally {
                                        if (mounted) setState(() => _busy = false);
                                      }
                                    },
                              icon: Icon(Icons.picture_as_pdf_outlined, size: 15, color: t.accent),
                              label: Text('PDF', style: TypeScale.caption(t.accent).copyWith(fontWeight: FontWeight.w700)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      setState(() => _busy = true);
                                      try {
                                        final res = await LedgerExport.saveTripSettlementCsv(
                                          tripName: _tripName(),
                                          expenses: resolvedExpenses,
                                          summary: summary,
                                        );
                                        if (context.mounted) showExportSavedSnackBar(context, res);
                                      } finally {
                                        if (mounted) setState(() => _busy = false);
                                      }
                                    },
                              icon: Icon(Icons.table_chart_outlined, size: 15, color: t.ink),
                              label: Text('Excel', style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w600)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : () => _copyWhatsAppSummary(summary),
                              icon: Icon(Icons.copy_outlined, size: 15, color: t.inkSoft),
                              label: Text('Copy', style: TypeScale.caption(t.inkSoft).copyWith(fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

