import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/bank_statement_pdf_parser.dart';
import '../../core/money.dart';
import '../../core/pdf_statement_service.dart';
import '../../l10n/copy.dart';
import '../../state/ledger.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/hairline.dart';
import '../widgets/primary_button.dart';

Future<void> showPdfStatementImportSheet(
  BuildContext context, {
  PickedPdfFile? initialFile,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => PdfStatementImportSheet(initialFile: initialFile),
  );
}

class PdfStatementImportSheet extends ConsumerStatefulWidget {
  const PdfStatementImportSheet({super.key, this.initialFile});

  final PickedPdfFile? initialFile;

  @override
  ConsumerState<PdfStatementImportSheet> createState() =>
      _PdfStatementImportSheetState();
}

class _PdfStatementImportSheetState
    extends ConsumerState<PdfStatementImportSheet> {
  final TextEditingController _passwordController = TextEditingController();
  PickedPdfFile? _pickedFile;
  PdfStatementParseResult? _parseResult;
  bool _needsPassword = false;
  bool _obscurePassword = true;
  bool _isBusy = false;
  bool _includeCredits = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _pickedFile = widget.initialFile;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _attemptParse(password: null);
      });
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _errorText = null;
    });

    try {
      final picked = await ref.read(pdfStatementServiceProvider).pickPdfFile();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _isBusy = false);
        return;
      }

      setState(() {
        _pickedFile = picked;
        _parseResult = null;
        _needsPassword = false;
        _passwordController.clear();
        _includeCredits = false;
      });
      await _attemptParse(password: null);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorText = 'Could not pick PDF: $e';
      });
    }
  }

  Future<void> _attemptParse({String? password}) async {
    final file = _pickedFile;
    if (file == null) return;

    setState(() {
      _isBusy = true;
      _errorText = null;
    });

    final result = ref
        .read(pdfStatementServiceProvider)
        .parsePdfBytes(file.bytes, password: password);

    if (!mounted) return;

    switch (result.status) {
      case PdfStatementLoadStatus.passwordRequired:
        setState(() {
          _isBusy = false;
          _needsPassword = true;
          _parseResult = null;
          _errorText = null;
        });
      case PdfStatementLoadStatus.invalidPassword:
        setState(() {
          _isBusy = false;
          _needsPassword = true;
          _parseResult = null;
          _errorText = result.errorMessage ??
              'Incorrect PDF password. Please check and try again.';
        });
      case PdfStatementLoadStatus.error:
        setState(() {
          _isBusy = false;
          _needsPassword = false;
          _parseResult = result;
          _errorText = result.errorMessage ?? 'Unable to read this PDF.';
        });
      case PdfStatementLoadStatus.success:
        setState(() {
          _isBusy = false;
          _needsPassword = false;
          _parseResult = result;
          _errorText = result.transactions.isEmpty
              ? 'No bank statement transactions were detected in this PDF.'
              : null;
        });
    }
  }

  Future<void> _unlockWithPassword() async {
    final pwd = _passwordController.text;
    if (pwd.isEmpty) {
      setState(() {
        _errorText = 'Please enter the PDF password to unlock this statement.';
      });
      return;
    }
    await _attemptParse(password: pwd);
  }

  Future<void> _confirmImport() async {
    final parsed = _parseResult;
    if (parsed == null || parsed.transactions.isEmpty || _isBusy) return;

    setState(() {
      _isBusy = true;
      _errorText = null;
    });

    try {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final summary = await ref
          .read(ledgerProvider.notifier)
          .importBankStatementTransactions(
            parsed.transactions,
            includeCredits: _includeCredits,
          );
      if (!mounted) return;

      HapticFeedback.mediumImpact();
      Navigator.pop(context);

      final importedDates = summary.importedTxns.map((t) => t.localDate).toList()
        ..sort();
      final dateSuffix = importedDates.isEmpty
          ? ''
          : importedDates.first == importedDates.last
              ? ' (${DateFormat('d MMM yyyy').format(importedDates.first.dateTime)})'
              : ' (${DateFormat('d MMM').format(importedDates.first.dateTime)} – ${DateFormat('d MMM').format(importedDates.last.dateTime)})';

      final String message;
      if (summary.importedCount == 0 && summary.skippedDuplicateCount > 0) {
        message =
            'All ${summary.skippedDuplicateCount} statement transactions were already imported.';
      } else if (summary.skippedDuplicateCount > 0) {
        message =
            'Added ${summary.importedCount} transactions$dateSuffix (${summary.skippedDuplicateCount} duplicates skipped).';
      } else {
        message =
            'Added ${summary.importedCount} transaction${summary.importedCount == 1 ? '' : 's'} to spending$dateSuffix!';
      }

      messenger?.showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorText = 'Import failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(Space.cardRadius)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                  vertical: Space.x3,
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: t.accentTint,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.picture_as_pdf_outlined,
                        size: 20,
                        color: t.accent,
                      ),
                    ),
                    const SizedBox(width: Space.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Import Bank Statement',
                            style: TypeScale.title(t.ink).copyWith(fontSize: 18),
                          ),
                          Text(
                            '100% offline · No SMS or email needed',
                            style: TypeScale.caption(t.inkSoft),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: t.inkSoft),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Hairline(),
              if (_isPreviewReady) ...[
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      Space.margin,
                      Space.margin,
                      Space.margin,
                      Space.x3,
                    ),
                    child: _buildPreviewContent(t, _parseResult!),
                  ),
                ),
                const Hairline(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.margin,
                    Space.x3,
                    Space.margin,
                    Space.x4,
                  ),
                  child: _buildPreviewActions(t, _parseResult!),
                ),
              ] else
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(Space.margin),
                    child: _buildBody(t),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _isPreviewReady =>
      _pickedFile != null &&
      !_needsPassword &&
      _parseResult != null &&
      _parseResult!.status == PdfStatementLoadStatus.success &&
      _parseResult!.transactions.isNotEmpty;

  Widget _buildBody(PaperTokens t) {
    if (_pickedFile == null) {
      return _buildPickStep(t);
    }
    if (_needsPassword) {
      return _buildPasswordStep(t);
    }
    return _buildErrorOrEmptyStep(t);
  }

  Widget _buildPickStep(PaperTokens t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(Space.x4),
          decoration: BoxDecoration(
            color: t.paper,
            borderRadius: BorderRadius.circular(Space.controlRadius),
            border: Border.all(color: t.rule),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.shield_outlined, size: 18, color: t.accent),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Text(
                      'Parsed locally on your device',
                      style: TypeScale.heading(t.ink).copyWith(fontSize: 15),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.x2),
              Text(
                'Upload your bank account statement PDF (like SBI monthly statements). If the PDF is password protected, Pocket will ask for the password to unlock it and add your spends directly on their exact dates.',
                style: TypeScale.body(t.inkSoft).copyWith(fontSize: 13.5),
              ),
            ],
          ),
        ),
        if (_errorText != null) ...[
          const SizedBox(height: Space.x3),
          _buildErrorBanner(t, _errorText!),
        ],
        const SizedBox(height: Space.x5),
        PrimaryButton(
          label: _isBusy ? 'Opening Picker…' : 'Choose Statement PDF',
          onPressed: _isBusy ? null : _pickFile,
        ),
      ],
    );
  }

  Widget _buildPasswordStep(PaperTokens t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildFileChip(t),
        const SizedBox(height: Space.x4),
        Row(
          children: [
            Icon(Icons.lock_outline_rounded, size: 18, color: t.accent),
            const SizedBox(width: Space.x2),
            Text(
              'Password Protected PDF',
              style: TypeScale.heading(t.ink).copyWith(fontSize: 15),
            ),
          ],
        ),
        const SizedBox(height: Space.x1),
        Text(
          'Enter the password to open this bank statement. Your password is only used once in memory and never saved.',
          style: TypeScale.caption(t.inkSoft),
        ),
        const SizedBox(height: Space.x3),
        TextField(
          controller: _passwordController,
          autofocus: true,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _unlockWithPassword(),
          style: TypeScale.body(t.ink),
          cursorColor: t.accent,
          decoration: InputDecoration(
            labelText: 'PDF Password',
            hintText: 'Enter statement password',
            labelStyle: TypeScale.caption(t.inkSoft),
            hintStyle: TypeScale.caption(t.inkSoft),
            prefixIcon: Icon(Icons.key_rounded, size: 18, color: t.inkSoft),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
                color: t.inkSoft,
              ),
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
            ),
            filled: true,
            fillColor: t.paper,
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
              borderSide: BorderSide(color: t.accent, width: 1.5),
            ),
          ),
        ),
        if (_errorText != null) ...[
          const SizedBox(height: Space.x3),
          _buildErrorBanner(t, _errorText!),
        ],
        const SizedBox(height: Space.x4),
        Row(
          children: [
            Expanded(
              child: GhostButton(
                label: 'Change PDF',
                onPressed: _isBusy ? null : _pickFile,
              ),
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              flex: 2,
              child: PrimaryButton(
                label: _isBusy ? 'Unlocking…' : 'Unlock & Read',
                onPressed: _isBusy ? null : _unlockWithPassword,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreviewContent(PaperTokens t, PdfStatementParseResult result) {
    final debits = result.debits;
    final credits = result.credits;
    final visibleList =
        _includeCredits ? result.transactions : debits;
    final totalDebitPaise =
        debits.fold<int>(0, (sum, item) => sum + item.amountPaise);
    final totalCreditPaise =
        credits.fold<int>(0, (sum, item) => sum + item.amountPaise);

    final dates = result.transactions.map((e) => e.localDate).toList()..sort();
    final rangeText = dates.isNotEmpty
        ? '${DateFormat('d MMM').format(dates.first.dateTime)} – ${DateFormat('d MMM yyyy').format(dates.last.dateTime)}'
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildFileChip(t, subtitle: result.detectedBankName),
        const SizedBox(height: Space.x3),
        Container(
          padding: const EdgeInsets.all(Space.x3),
          decoration: BoxDecoration(
            color: t.accentTint,
            borderRadius: BorderRadius.circular(Space.controlRadius),
            border: Border.all(color: t.accent.withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${debits.length} spend${debits.length == 1 ? '' : 's'} detected',
                    style: TypeScale.heading(t.ink).copyWith(fontSize: 15),
                  ),
                  Text(
                    Money.formatPaise(totalDebitPaise),
                    style: TypeScale.money(t.accent, size: 16).copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (rangeText.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  rangeText,
                  style: TypeScale.caption(t.inkSoft),
                ),
              ],
            ],
          ),
        ),
        if (credits.isNotEmpty) ...[
          const SizedBox(height: Space.x2),
          Material(
            color: t.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Space.controlRadius),
              side: BorderSide(color: t.rule),
            ),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: Text(
                'Include ${credits.length} incoming credit${credits.length == 1 ? '' : 's'} (${Money.formatPaise(totalCreditPaise)})',
                style: TypeScale.body(t.ink).copyWith(fontSize: 13.5),
              ),
              subtitle: Text(
                'Adds credits as refunds on their statement dates',
                style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 11.5),
              ),
              value: _includeCredits,
              activeThumbColor: t.paper,
              activeTrackColor: t.accent,
              onChanged: (v) => setState(() => _includeCredits = v),
            ),
          ),
        ],
        const SizedBox(height: Space.x3),
        Text(
          'Preview (${visibleList.length} will be added directly on exact dates)',
          style: TypeScale.caption(t.inkSoft).copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: Space.x2),
        Container(
          constraints: const BoxConstraints(maxHeight: 230),
          decoration: BoxDecoration(
            color: t.paper,
            borderRadius: BorderRadius.circular(Space.controlRadius),
            border: Border.all(color: t.rule),
          ),
          child: visibleList.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: Text(
                    'No debit spends found. Toggle credits above to import incoming transfers.',
                    style: TypeScale.caption(t.inkSoft),
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: visibleList.length,
                  separatorBuilder: (_, _) => const Hairline(),
                  itemBuilder: (ctx, i) {
                    final item = visibleList[i];
                    final dateStr =
                        DateFormat('d MMM').format(item.localDate.dateTime);
                    final hasRemark = item.note.isNotEmpty &&
                        item.note != 'Bank Statement' &&
                        item.note.toLowerCase() != item.merchant.toLowerCase();
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 48,
                            child: Text(
                              dateStr,
                              style: TypeScale.caption(t.inkSoft),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.merchant,
                                  style: TypeScale.body(t.ink).copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (hasRemark)
                                  Text(
                                    item.note,
                                    style: TypeScale.caption(t.inkSoft)
                                        .copyWith(fontSize: 11.5),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            Money.formatPaise(
                              item.amountPaise,
                              withSign: !item.isDebit,
                            ),
                            style: TypeScale.money(
                              item.isDebit ? t.ink : t.accent,
                              size: 14,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (_errorText != null) ...[
          const SizedBox(height: Space.x3),
          _buildErrorBanner(t, _errorText!),
        ],
      ],
    );
  }

  Widget _buildPreviewActions(PaperTokens t, PdfStatementParseResult result) {
    final visibleCount = _includeCredits
        ? result.transactions.length
        : result.debits.length;
    return Row(
      children: [
        Expanded(
          child: GhostButton(
            label: Copy.cancel,
            onPressed: _isBusy ? null : () => Navigator.pop(context),
          ),
        ),
        const SizedBox(width: Space.x3),
        Expanded(
          flex: 2,
          child: PrimaryButton(
            label: _isBusy
                ? 'Importing…'
                : 'Add $visibleCount ${visibleCount == 1 ? 'Spend' : (_includeCredits ? 'Transactions' : 'Spends')}',
            onPressed: (_isBusy || visibleCount == 0) ? null : _confirmImport,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorOrEmptyStep(PaperTokens t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildFileChip(t),
        const SizedBox(height: Space.x3),
        _buildErrorBanner(
          t,
          _errorText ?? 'Could not find statement rows in this PDF.',
        ),
        const SizedBox(height: Space.x4),
        PrimaryButton(
          label: 'Choose Another PDF',
          onPressed: _isBusy ? null : _pickFile,
        ),
      ],
    );
  }

  Widget _buildFileChip(PaperTokens t, {String? subtitle}) {
    final filename = _pickedFile?.filename ?? 'statement.pdf';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.paper,
        borderRadius: BorderRadius.circular(Space.controlRadius),
        border: Border.all(color: t.rule),
      ),
      child: Row(
        children: [
          Icon(Icons.description_outlined, size: 18, color: t.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  filename,
                  style: TypeScale.body(t.ink).copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 11.5),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(PaperTokens t, String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.overTint,
        borderRadius: BorderRadius.circular(Space.controlRadius),
        border: Border.all(color: t.over.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: t.over),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TypeScale.caption(t.over).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
