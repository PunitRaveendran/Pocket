import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/export.dart';
import '../../core/export_file_saver.dart';
import '../../core/money.dart';
import '../../core/pdf_export.dart';
import '../../data/models.dart';
import '../../domain/trip_splitter.dart';
import '../../state/ledger.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/hairline.dart';
import 'export_picker_sheet.dart';
import 'split_sheet.dart';

Future<void> showFriendLedgerSheet(
  BuildContext context, {
  required String friendName,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => FriendLedgerSheet(friendName: friendName),
  );
}

class FriendLedgerSheet extends ConsumerStatefulWidget {
  const FriendLedgerSheet({
    super.key,
    required this.friendName,
  });

  final String friendName;

  @override
  ConsumerState<FriendLedgerSheet> createState() => _FriendLedgerSheetState();
}

class _FriendLedgerSheetState extends ConsumerState<FriendLedgerSheet> {
  bool _includeSettled = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final ledger = ref.watch(ledgerProvider).valueOrNull;
    final hide = ledger?.settings.hideAmounts ?? false;

    final key = widget.friendName.trim().toLowerCase();
    final matchingSplits = (ledger?.friendSplits ?? const <FriendSplit>[])
        .where((s) => s.friendName.trim().toLowerCase() == key)
        .where((s) => _includeSettled || !s.isSettled)
        .toList();

    final passbook = FriendPassbook.fromSplits(
      friendName: widget.friendName,
      splits: matchingSplits,
    );

    final net = passbook.netBalancePaise;
    final dateStr = DateFormat('dd / MM / yyyy').format(passbook.asOfDate.dateTime);
    final green = t.accent;
    final red = t.over;
    final netColor = net > 0 ? green : (net < 0 ? red : t.inkSoft);

    final statusMsg = net < 0
        ? 'You need to give an amount of ${Money.formatPaise(net.abs(), hide: hide)}.'
        : net > 0
            ? 'You will get back an amount of ${Money.formatPaise(net, hide: hide)}.'
            : 'All settled up with ${widget.friendName}.';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      decoration: BoxDecoration(
        color: t.paper,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: t.rule, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            // Passbook Header
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.margin, Space.x4, Space.margin, Space.x2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          widget.friendName,
                          style: TypeScale.title(t.ink).copyWith(fontSize: 22),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        'Date: $dateStr',
                        style: TypeScale.caption(t.inkSoft).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    statusMsg,
                    style: TypeScale.body(netColor).copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: Space.x3),
                  // 3-Column Summary Box (matching passbook screenshot)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: t.card,
                      border: Border.all(color: t.rule),
                      borderRadius: BorderRadius.circular(Space.controlRadius),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Total Credit(+)',
                                style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 11),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  Money.formatPaise(passbook.totalCreditPaise, hide: hide),
                                  style: TypeScale.money(green, size: 14),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                'Total Debit(-)',
                                style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 11),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  Money.formatPaise(passbook.totalDebitPaise, hide: hide),
                                  style: TypeScale.money(red, size: 14),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Net Balance',
                                style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 11),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  Money.formatPaise(net, hide: hide, withSign: true),
                                  style: TypeScale.money(netColor, size: 14),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x2),
                  Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: const Text('Active Only'),
                                selected: !_includeSettled,
                                selectedColor: t.accentTint,
                                onSelected: (_) => setState(() => _includeSettled = false),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                label: const Text('All History'),
                                selected: _includeSettled,
                                selectedColor: t.accentTint,
                                onSelected: (_) => setState(() => _includeSettled = true),
                              ),
                            ],
                          ),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          showSplitSheet(
                            context,
                            initialFriendName: widget.friendName,
                          );
                        },
                        icon: Icon(Icons.add, size: 16, color: t.accent),
                        label: Text('Add Entry', style: TypeScale.caption(t.accent).copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Column Header Row
            Container(
              color: t.card,
              padding: const EdgeInsets.symmetric(horizontal: Space.margin, vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: Text('Date', style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700)),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text('Notes', style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700)),
                  ),
                  SizedBox(
                    width: 58,
                    child: Text(
                      'Debit',
                      textAlign: TextAlign.right,
                      style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  SizedBox(
                    width: 58,
                    child: Text(
                      'Credit',
                      textAlign: TextAlign.right,
                      style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      'Bal',
                      textAlign: TextAlign.right,
                      style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const Hairline(),

            // Ledger Rows
            Expanded(
              child: passbook.entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No entries shown for ${widget.friendName}.',
                          style: TypeScale.body(t.inkSoft),
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: passbook.entries.length,
                      separatorBuilder: (_, _) => const Hairline(),
                      itemBuilder: (ctx, i) {
                        final e = passbook.entries[i];
                        final s = e.split;
                        final dStr = DateFormat('d MMM yy').format(s.localDate.dateTime);
                        final tStr = DateFormat('hh:mm a').format(s.occurredAt);
                        final balColor = e.runningBalancePaise > 0
                            ? green
                            : (e.runningBalancePaise < 0 ? red : t.inkSoft);

                        return InkWell(
                          onTap: () => showSplitSheet(context, editing: s),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Space.margin, vertical: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 68,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(dStr, style: TypeScale.caption(t.ink).copyWith(fontSize: 11, fontWeight: FontWeight.w600)),
                                      Text(tStr, style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 10)),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    s.note.isNotEmpty ? s.note : 'Split',
                                    style: TypeScale.caption(t.ink).copyWith(
                                      fontSize: 12,
                                      decoration: s.isSettled ? TextDecoration.lineThrough : null,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 58,
                                  child: Text(
                                    e.debitPaise > 0 ? Money.formatPaise(e.debitPaise, hide: hide) : '',
                                    textAlign: TextAlign.right,
                                    style: TypeScale.caption(red).copyWith(fontWeight: FontWeight.w700, fontSize: 12),
                                  ),
                                ),
                                SizedBox(
                                  width: 58,
                                  child: Text(
                                    e.creditPaise > 0 ? Money.formatPaise(e.creditPaise, hide: hide) : '',
                                    textAlign: TextAlign.right,
                                    style: TypeScale.caption(green).copyWith(fontWeight: FontWeight.w700, fontSize: 12),
                                  ),
                                ),
                                SizedBox(
                                  width: 64,
                                  child: Text(
                                    Money.formatPaise(e.runningBalancePaise, hide: hide, withSign: true),
                                    textAlign: TextAlign.right,
                                    style: TypeScale.caption(balColor).copyWith(fontWeight: FontWeight.w700, fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Bottom Export Actions
            const Hairline(),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.margin, Space.x3, Space.margin, Space.x4),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        side: BorderSide(color: t.accent),
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              try {
                                final result = await SummaryPdfExporter.saveFriendLedgerPdf(
                                  passbook,
                                  includeSettled: _includeSettled,
                                );
                                if (context.mounted) showExportSavedSnackBar(context, result);
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      icon: Icon(Icons.picture_as_pdf_outlined, size: 16, color: t.accent),
                      label: Text('Export PDF', style: TypeScale.caption(t.accent).copyWith(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        side: BorderSide(color: t.rule),
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              try {
                                final result = await LedgerExport.saveFriendLedgerCsv(passbook);
                                if (context.mounted) showExportSavedSnackBar(context, result);
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      icon: Icon(Icons.table_chart_outlined, size: 16, color: t.ink),
                      label: Text('Excel (.csv)', style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Share PDF',
                    icon: Icon(Icons.share_outlined, color: t.inkSoft),
                    onPressed: _busy
                        ? null
                        : () async {
                            setState(() => _busy = true);
                            try {
                              final result = await SummaryPdfExporter.saveFriendLedgerPdf(
                                passbook,
                                includeSettled: _includeSettled,
                              );
                              await ExportFileSaver.shareFile(result, title: 'Share ${widget.friendName} Statement');
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
