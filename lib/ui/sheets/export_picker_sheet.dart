import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/dates.dart';
import '../../core/export.dart';
import '../../core/export_file_saver.dart';
import '../../core/money.dart';
import '../../core/pdf_export.dart';
import '../../data/models.dart';
import '../../state/ledger.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/hairline.dart';

/// Human-friendly title for a pay cycle, using full month name when starting on day 1.
String formatCycleTitle(PayCycle cycle, {required int cycleStartDay}) {
  if (cycleStartDay == 1 &&
      cycle.start.day == 1 &&
      cycle.start.month == cycle.endInclusive.month &&
      cycle.start.year == cycle.endInclusive.year) {
    return DateFormat('MMMM yyyy').format(cycle.start.dateTime);
  }
  if (cycle.start.year == cycle.endInclusive.year) {
    final startStr = DateFormat('d MMM').format(cycle.start.dateTime);
    final endStr = DateFormat('d MMM yyyy').format(cycle.endInclusive.dateTime);
    return '$startStr – $endStr';
  }
  final startStr = DateFormat('d MMM yyyy').format(cycle.start.dateTime);
  final endStr = DateFormat('d MMM yyyy').format(cycle.endInclusive.dateTime);
  return '$startStr – $endStr';
}

String formatCycleRange(PayCycle cycle) {
  final startStr = DateFormat('d MMM').format(cycle.start.dateTime);
  final endStr = DateFormat('d MMM yyyy').format(cycle.endInclusive.dateTime);
  return '$startStr – $endStr';
}

/// Shows a saved-file SnackBar with an instant "Open" action.
void showExportSavedSnackBar(BuildContext context, ExportFileResult result) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).clearSnackBars();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('Saved to Downloads: ${result.filename}'),
      action: SnackBarAction(
        label: 'Open',
        onPressed: () => ExportFileSaver.openFile(result),
      ),
      duration: const Duration(seconds: 6),
    ),
  );
}

/// Bottom sheet allowing the user to select any billing cycle / month
/// (current, previous, or earlier).
Future<PayCycle?> showCyclePickerSheet(
  BuildContext context, {
  required Ledger ledger,
  required PayCycle selectedCycle,
}) {
  final cycles = availableCycles(ledger);
  final today = LocalDate.today();
  final currentCycle = PayCycle.containing(today, ledger.settings.cycleStartDay);
  final prevCycle = currentCycle.previous(ledger.settings.cycleStartDay);

  return showModalBottomSheet<PayCycle>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final t = TokenScope.of(ctx);
      final hide = ledger.settings.hideAmounts;

      return SafeArea(
        child: DraggableScrollableSheet(
          initialChildSize: 0.55,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          expand: false,
          builder: (_, controller) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: Space.x3),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: t.rule, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.margin, Space.x4, Space.margin, Space.x2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Select Month / Cycle', style: TypeScale.title(t.ink)),
                    const SizedBox(height: 2),
                    Text(
                      'View insights or export PDF / Excel statements for any month.',
                      style: TypeScale.caption(t.inkSoft),
                    ),
                  ],
                ),
              ),
              const Hairline(),
              Expanded(
                child: ListView.separated(
                  controller: controller,
                  itemCount: cycles.length,
                  separatorBuilder: (_, _) => const Hairline(),
                  itemBuilder: (_, index) {
                    final c = cycles[index];
                    final isSelected = c == selectedCycle;
                    final isCurrent = c == currentCycle;
                    final isPrev = c == prevCycle;

                    final txnCount = ledger.transactions.where((x) => c.contains(x.localDate)).length;
                    final spent = ordinaryThisCycle(ledger, c) + extraThisCycle(ledger, c);

                    String? badge;
                    if (isCurrent) {
                      badge = 'Current';
                    } else if (isPrev) {
                      badge = 'Last month';
                    }

                    return ListTile(
                      selected: isSelected,
                      selectedTileColor: t.accentTint.withValues(alpha: 0.45),
                      contentPadding: const EdgeInsets.symmetric(horizontal: Space.margin, vertical: 4),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              formatCycleTitle(c, cycleStartDay: ledger.settings.cycleStartDay),
                              style: TypeScale.body(t.ink).copyWith(
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isCurrent ? t.accentTint : t.card,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: isCurrent ? t.accent.withValues(alpha: 0.3) : t.rule),
                              ),
                              child: Text(
                                badge,
                                style: TypeScale.caption(isCurrent ? t.accent : t.inkSoft).copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '${formatCycleRange(c)} · $txnCount ${txnCount == 1 ? 'record' : 'records'}',
                        style: TypeScale.caption(t.inkSoft),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            Money.formatPaise(spent, hide: hide),
                            style: TypeScale.money(t.ink, size: 14),
                          ),
                          if (isSelected) ...[
                            const SizedBox(width: 8),
                            Icon(Icons.check_circle, size: 18, color: t.accent),
                          ],
                        ],
                      ),
                      onTap: () => Navigator.of(ctx).pop(c),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Bottom sheet allowing the user to pick any month/cycle and export either
/// PDF Statement or Excel/Sheets (.csv) file.
Future<void> showCycleExportSheet(
  BuildContext context, {
  required Ledger ledger,
  PayCycle? initialCycle,
}) {
  final today = LocalDate.today();
  final cycles = availableCycles(ledger);
  final initial = initialCycle ?? PayCycle.containing(today, ledger.settings.cycleStartDay);

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _CycleExportSheet(
      ledger: ledger,
      cycles: cycles,
      initialCycle: initial,
    ),
  );
}

class _CycleExportSheet extends StatefulWidget {
  const _CycleExportSheet({
    required this.ledger,
    required this.cycles,
    required this.initialCycle,
  });

  final Ledger ledger;
  final List<PayCycle> cycles;
  final PayCycle initialCycle;

  @override
  State<_CycleExportSheet> createState() => _CycleExportSheetState();
}

class _CycleExportSheetState extends State<_CycleExportSheet> {
  late PayCycle _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialCycle;
  }

  Future<void> _handlePdf({required bool share}) async {
    setState(() => _busy = true);
    try {
      final result = await SummaryPdfExporter.saveSummaryPdf(widget.ledger, targetCycle: _selected);
      if (share) {
        await ExportFileSaver.shareFile(result, title: 'Share Statement');
      }
      if (mounted) {
        Navigator.of(context).pop();
        showExportSavedSnackBar(context, result);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to export PDF: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleCsv({required bool share}) async {
    setState(() => _busy = true);
    try {
      final result = await LedgerExport.saveCycleCsv(widget.ledger, _selected);
      if (share) {
        await ExportFileSaver.shareFile(result, title: 'Share Spreadsheet');
      }
      if (mounted) {
        Navigator.of(context).pop();
        showExportSavedSnackBar(context, result);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to export CSV: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final ledger = widget.ledger;
    final startDay = ledger.settings.cycleStartDay;
    final currentCycle = PayCycle.containing(LocalDate.today(), startDay);
    final txnCount = ledger.transactions.where((x) => _selected.contains(x.localDate)).length;
    final totalSpent = ordinaryThisCycle(ledger, _selected) + extraThisCycle(ledger, _selected);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.margin, Space.x4, Space.margin, Space.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: t.rule, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: Space.x4),
            Text('Export Monthly Statement', style: TypeScale.title(t.ink)),
            const SizedBox(height: 2),
            Text(
              'Choose any month to download or share as PDF or Excel (.csv).',
              style: TypeScale.caption(t.inkSoft),
            ),
            const SizedBox(height: Space.x4),

            // Month chip selector (scrollable)
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: widget.cycles.length,
                separatorBuilder: (_, _) => const SizedBox(width: Space.x2),
                itemBuilder: (_, index) {
                  final c = widget.cycles[index];
                  final isSelected = c == _selected;
                  final label = formatCycleTitle(c, cycleStartDay: startDay) +
                      (c == currentCycle ? ' (Current)' : '');

                  return ChoiceChip(
                    label: Text(
                      label,
                      style: TypeScale.caption(isSelected ? t.accent : t.ink).copyWith(
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: t.accentTint,
                    backgroundColor: t.card,
                    side: BorderSide(color: isSelected ? t.accent : t.rule),
                    onSelected: _busy
                        ? null
                        : (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _selected = c);
                          },
                  );
                },
              ),
            ),
            const SizedBox(height: Space.x3),

            // Preview card for chosen month
            Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: Space.x3),
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(Space.controlRadius),
                border: Border.all(color: t.rule),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatCycleRange(_selected),
                        style: TypeScale.body(t.ink).copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '$txnCount ${txnCount == 1 ? 'transaction' : 'transactions'} recorded',
                        style: TypeScale.caption(t.inkSoft),
                      ),
                    ],
                  ),
                  Text(
                    Money.formatPaise(totalSpent, hide: ledger.settings.hideAmounts),
                    style: TypeScale.money(t.ink, size: 16),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.x4),

            _ExportOptionTile(
              icon: Icons.picture_as_pdf_outlined,
              iconColor: t.accent,
              title: 'Download PDF Statement',
              subtitle: 'Full summary, category breakdown & itemized list',
              busy: _busy,
              onTap: () => _handlePdf(share: false),
              onShare: () => _handlePdf(share: true),
            ),
            const SizedBox(height: Space.x2),
            _ExportOptionTile(
              icon: Icons.table_chart_outlined,
              iconColor: t.ink,
              title: 'Download Excel / Sheets (.csv)',
              subtitle: 'Opens cleanly in Microsoft Excel or Google Sheets',
              busy: _busy,
              onTap: () => _handleCsv(share: false),
              onShare: () => _handleCsv(share: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet allowing export of a single outing session as PDF or Excel (.csv).
Future<void> showOutingExportSheet(
  BuildContext context, {
  required Ledger ledger,
  required Outing outing,
  required List<Txn> txns,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _OutingExportSheet(
      ledger: ledger,
      outing: outing,
      txns: txns,
    ),
  );
}

class _OutingExportSheet extends StatefulWidget {
  const _OutingExportSheet({
    required this.ledger,
    required this.outing,
    required this.txns,
  });

  final Ledger ledger;
  final Outing outing;
  final List<Txn> txns;

  @override
  State<_OutingExportSheet> createState() => _OutingExportSheetState();
}

class _OutingExportSheetState extends State<_OutingExportSheet> {
  bool _busy = false;

  Future<void> _handlePdf({required bool share}) async {
    setState(() => _busy = true);
    try {
      final result = await SummaryPdfExporter.saveOutingPdf(
        widget.ledger,
        outing: widget.outing,
        txns: widget.txns,
      );
      if (share) {
        await ExportFileSaver.shareFile(result, title: 'Share Outing Statement');
      }
      if (mounted) {
        Navigator.of(context).pop();
        showExportSavedSnackBar(context, result);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to export outing PDF: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleCsv({required bool share}) async {
    setState(() => _busy = true);
    try {
      final result = await LedgerExport.saveOutingCsv(
        widget.ledger,
        outing: widget.outing,
        txns: widget.txns,
      );
      if (share) {
        await ExportFileSaver.shareFile(result, title: 'Share Outing Spreadsheet');
      }
      if (mounted) {
        Navigator.of(context).pop();
        showExportSavedSnackBar(context, result);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to export outing CSV: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _copyCsv() {
    final csv = LedgerExport.toOutingCsv(
      widget.ledger,
      outing: widget.outing,
      txns: widget.txns,
    );
    Clipboard.setData(ClipboardData(text: csv));
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied "${widget.outing.title}" CSV to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final total = widget.txns.fold<int>(
      0,
      (sum, x) => sum + (x.direction == Direction.debit ? x.amountPaise : -x.amountPaise),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.margin, Space.x4, Space.margin, Space.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: t.rule, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: Space.x4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Export "${widget.outing.title}"', style: TypeScale.title(t.ink)),
                      const SizedBox(height: 2),
                      Text(
                        '${DateFormat('d MMM yyyy').format(widget.outing.localDate.dateTime)} · ${widget.txns.length} ${widget.txns.length == 1 ? 'item' : 'items'}',
                        style: TypeScale.caption(t.inkSoft),
                      ),
                    ],
                  ),
                ),
                Text(
                  Money.formatPaise(total, hide: widget.ledger.settings.hideAmounts),
                  style: TypeScale.money(t.ink, size: 17),
                ),
              ],
            ),
            const SizedBox(height: Space.x4),
            _ExportOptionTile(
              icon: Icons.picture_as_pdf_outlined,
              iconColor: t.accent,
              title: 'Export as PDF Statement',
              subtitle: 'Save itemized trip receipt directly to Downloads',
              busy: _busy,
              onTap: () => _handlePdf(share: false),
              onShare: () => _handlePdf(share: true),
            ),
            const SizedBox(height: Space.x2),
            _ExportOptionTile(
              icon: Icons.table_chart_outlined,
              iconColor: t.ink,
              title: 'Export as Excel / Sheets (.csv)',
              subtitle: 'Save spreadsheet for Excel or Google Sheets',
              busy: _busy,
              onTap: () => _handleCsv(share: false),
              onShare: () => _handleCsv(share: true),
            ),
            const SizedBox(height: Space.x2),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _busy ? null : _copyCsv,
                icon: Icon(Icons.copy_outlined, size: 16, color: t.inkSoft),
                label: Text('Copy CSV to Clipboard', style: TypeScale.caption(t.inkSoft)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportOptionTile extends StatelessWidget {
  const _ExportOptionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.onTap,
    required this.onShare,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(Space.controlRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: Space.x3),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(Space.controlRadius),
          border: Border.all(color: t.rule),
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: iconColor),
            const SizedBox(width: Space.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TypeScale.body(t.ink).copyWith(fontWeight: FontWeight.w600)),
                  Text(subtitle, style: TypeScale.caption(t.inkSoft)),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.share_outlined, size: 18, color: t.inkSoft),
              tooltip: 'Share',
              onPressed: busy ? null : onShare,
            ),
          ],
        ),
      ),
    );
  }
}

