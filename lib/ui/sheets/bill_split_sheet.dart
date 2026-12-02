import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/ledger.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/category_icon.dart';
import '../widgets/chips.dart';

import '../widgets/primary_button.dart';

Future<bool?> showBillSplitSheet(
  BuildContext context, {
  required int totalAmountPaise,
  String merchant = '',
  LocalDate? initialDate,
  String? initialCategoryId,
  String? pendingInboxId,
  bool allowEditTotal = false,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => BillSplitSheet(
      totalAmountPaise: totalAmountPaise,
      merchant: merchant,
      initialDate: initialDate,
      initialCategoryId: initialCategoryId,
      pendingInboxId: pendingInboxId,
      allowEditTotal: allowEditTotal,
    ),
  );
}

class BillSplitSheet extends ConsumerStatefulWidget {
  const BillSplitSheet({
    super.key,
    required this.totalAmountPaise,
    this.merchant = '',
    this.initialDate,
    this.initialCategoryId,
    this.pendingInboxId,
    this.allowEditTotal = false,
  });

  final int totalAmountPaise;
  final String merchant;
  final LocalDate? initialDate;
  final String? initialCategoryId;
  final String? pendingInboxId;
  final bool allowEditTotal;

  @override
  ConsumerState<BillSplitSheet> createState() => _BillSplitSheetState();
}

class _CustomFriendEntry {
  final TextEditingController nameController;
  final TextEditingController amountController;

  _CustomFriendEntry({String name = '', String amountRupees = ''})
      : nameController = TextEditingController(text: name),
        amountController = TextEditingController(text: amountRupees);

  void dispose() {
    nameController.dispose();
    amountController.dispose();
  }
}

class _BillSplitSheetState extends ConsumerState<BillSplitSheet> {
  late int _totalPaise;
  late TextEditingController _totalController;
  late TextEditingController _merchantController;
  late TextEditingController _friendsController;
  late TextEditingController _myShareController;
  final List<_CustomFriendEntry> _customFriends = [];

  late String _categoryId;
  late LocalDate _date;
  bool _isEqualSplit = true;
  int _stepperCount = 2; // Total people including user
  Bucket _bucket = Bucket.daily;
  final TextEditingController _outingTitleController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _totalPaise = widget.totalAmountPaise > 0 ? widget.totalAmountPaise : 10000;
    _totalController = TextEditingController(
      text: Money.formatRupeesWithoutSymbol(_totalPaise),
    );
    _merchantController = TextEditingController(text: widget.merchant);
    _friendsController = TextEditingController();
    _myShareController = TextEditingController();
    _categoryId = widget.initialCategoryId ?? 'food';
    _date = widget.initialDate ?? LocalDate.today();

    _updateMyShareDefault();
    _syncToCustomFriends();
  }

  @override
  void dispose() {
    _totalController.dispose();
    _merchantController.dispose();
    _friendsController.dispose();
    _myShareController.dispose();
    _outingTitleController.dispose();
    for (final f in _customFriends) {
      f.dispose();
    }
    super.dispose();
  }

  void _syncToCustomFriends() {
    final currentNames = _parsedFriendNames();
    final friendCount = max(1, currentNames.isNotEmpty ? currentNames.length : _stepperCount - 1);
    final totalFriendsPaise = _totalPaise > 0
        ? (_totalPaise - (_totalPaise ~/ (friendCount + 1)))
        : 0;
    final perFriendPaise = friendCount > 0 ? (totalFriendsPaise ~/ friendCount) : 0;

    for (final f in _customFriends) {
      f.dispose();
    }
    _customFriends.clear();

    for (var i = 0; i < friendCount; i++) {
      final name = i < currentNames.length ? currentNames[i] : 'Friend ${i + 1}';
      _customFriends.add(_CustomFriendEntry(
        name: name,
        amountRupees: perFriendPaise > 0 ? Money.formatRupeesWithoutSymbol(perFriendPaise) : '',
      ));
    }
  }

  void _updateMyShareDefault() {
    if (_totalPaise <= 0) return;
    final people = _computePeopleCount();
    final share = _totalPaise ~/ people;
    if (_isEqualSplit) {
      _myShareController.text = Money.formatRupeesWithoutSymbol(share);
    } else {
      _myShareController.clear();
    }
  }

  List<String> _parsedFriendNames() {
    return _friendsController.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  int _computePeopleCount() {
    final names = _parsedFriendNames();
    if (names.isNotEmpty) {
      return max(2, names.length + 1);
    }
    return max(2, _stepperCount);
  }

  int _computeMySharePaise() {
    if (_totalPaise <= 0) return 0;
    if (!_isEqualSplit) {
      if (_myShareController.text.trim().isNotEmpty) {
        final valPaise = Money.parseRupeesToPaise(_myShareController.text.trim());
        return valPaise.clamp(0, _totalPaise);
      }
      final friendsSum = _computeFriendsTotalPaise();
      return max(0, _totalPaise - friendsSum);
    }
    final people = _computePeopleCount();
    return _totalPaise ~/ people;
  }

  int _computeFriendsTotalPaise() {
    if (!_isEqualSplit) {
      var sum = 0;
      for (final f in _customFriends) {
        final p = Money.parseRupeesToPaise(f.amountController.text.trim());
        sum += p;
      }
      return sum;
    }
    final myShare = _computeMySharePaise();
    return max(0, _totalPaise - myShare);
  }

  void _toggleFriendChip(String name) {
    if (!_isEqualSplit) {
      final idx = _customFriends.indexWhere(
        (f) => f.nameController.text.trim().toLowerCase() == name.toLowerCase(),
      );
      if (idx != -1) {
        if (_customFriends.length > 1) {
          setState(() {
            final removed = _customFriends.removeAt(idx);
            removed.dispose();
          });
        }
      } else {
        final emptyIdx = _customFriends.indexWhere(
          (f) => f.nameController.text.trim().isEmpty || f.nameController.text.startsWith('Friend '),
        );
        setState(() {
          if (emptyIdx != -1) {
            _customFriends[emptyIdx].nameController.text = name;
          } else {
            _customFriends.add(_CustomFriendEntry(name: name, amountRupees: ''));
          }
        });
      }
      return;
    }
    final current = _parsedFriendNames();
    if (current.contains(name)) {
      current.remove(name);
    } else {
      current.add(name);
    }
    setState(() {
      _friendsController.text = current.join(', ');
      _stepperCount = max(2, current.length + 1);
      _updateMyShareDefault();
    });
  }

  Future<void> _submit() async {
    if (widget.allowEditTotal || _totalPaise <= 0) {
      _totalPaise = Money.parseRupeesToPaise(_totalController.text.trim());
    }

    if (_totalPaise <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid bill amount')),
      );
      return;
    }

    final friendsList = <({String friendName, int amountPaise})>[];
    int mySharePaise;
    int friendsTotalPaise;

    if (_isEqualSplit) {
      final rawNames = _parsedFriendNames();
      final peopleCount = _computePeopleCount();
      final friendCount = peopleCount - 1;
      friendsTotalPaise = _computeFriendsTotalPaise();

      if (friendCount <= 0 || friendsTotalPaise <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please specify friends to split with')),
        );
        return;
      }

      final sharePerFriend = friendsTotalPaise ~/ friendCount;
      var remainder = friendsTotalPaise % friendCount;

      for (var i = 0; i < friendCount; i++) {
        final name = i < rawNames.length ? rawNames[i] : 'Friend ${i + 1}';
        final friendShare = sharePerFriend + (remainder > 0 ? 1 : 0);
        if (remainder > 0) remainder--;
        friendsList.add((friendName: name, amountPaise: friendShare));
      }
      mySharePaise = _computeMySharePaise();
    } else {
      for (var i = 0; i < _customFriends.length; i++) {
        final entry = _customFriends[i];
        final name = entry.nameController.text.trim().isNotEmpty
            ? entry.nameController.text.trim()
            : 'Friend ${i + 1}';
        final paise = Money.parseRupeesToPaise(entry.amountController.text.trim());
        if (paise > 0) {
          friendsList.add((friendName: name, amountPaise: paise));
        }
      }

      if (friendsList.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter an amount for at least one friend')),
        );
        return;
      }

      friendsTotalPaise = friendsList.fold(0, (sum, f) => sum + f.amountPaise);
      mySharePaise = _computeMySharePaise();
    }

    final merchant = _merchantController.text.trim().isNotEmpty
        ? _merchantController.text.trim()
        : 'Bill Split';

    await ref.read(ledgerProvider.notifier).splitBill(
          totalAmountPaise: _totalPaise,
          mySharePaise: mySharePaise,
          friends: friendsList,
          date: _date,
          categoryId: _categoryId,
          merchant: merchant,
          note: 'Split with ${friendsList.map((f) => f.friendName).join(", ")}',
          pendingInboxId: widget.pendingInboxId,
          bucket: _bucket,
          outingTitle: _bucket == Bucket.outing ? _outingTitleController.text.trim() : null,
        );

    if (mounted) {
      Navigator.pop(context, true);
      final targetBucketLabel = _bucket == Bucket.outing ? 'Outings' : 'Today’s spend';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Recorded ${Money.formatPaise(mySharePaise)} to $targetBucketLabel and ${Money.formatPaise(friendsTotalPaise)} in Splits!',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final ledger = ref.watch(ledgerProvider).valueOrNull;
    final cats = (ledger?.categories ?? []).where((c) => c.id != 'income').toList();

    final pastFriends = ledger?.allFriendSuggestions ?? const [];

    final parsedNames = _parsedFriendNames();
    final peopleCount = _computePeopleCount();
    final friendCount = peopleCount - 1;
    final mySharePaise = _computeMySharePaise();
    final friendsTotalPaise = _computeFriendsTotalPaise();


    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      decoration: BoxDecoration(
        color: t.paper,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: t.rule, borderRadius: BorderRadius.circular(2)),
              ),

              // Scrollable Form
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(Space.margin, Space.x3, Space.margin, Space.x4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: t.accentTint,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.call_split_rounded, size: 20, color: t.accent),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Split with Friends', style: TypeScale.title(t.ink)),
                                Text(
                                  'Only your share will be charged to Today. The rest goes to Splits.',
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
                      const SizedBox(height: Space.x4),

                      // Total Bill Display / Input
                      Container(
                        padding: const EdgeInsets.all(Space.x3),
                        decoration: BoxDecoration(
                          color: t.card,
                          border: Border.all(color: t.rule),
                          borderRadius: BorderRadius.circular(Space.cardRadius),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'TOTAL BILL AMOUNT',
                              style: TypeScale.caption(t.inkSoft).copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            if (widget.allowEditTotal || _totalPaise <= 0)
                              TextField(
                                controller: _totalController,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                style: TypeScale.title(t.ink).copyWith(fontSize: 22, fontWeight: FontWeight.w800),
                                cursorColor: t.accent,
                                decoration: InputDecoration(
                                  prefixText: '₹ ',
                                  prefixStyle: TypeScale.title(t.ink).copyWith(fontSize: 22, fontWeight: FontWeight.w800),
                                  hintText: '100',
                                  isDense: true,
                                  border: InputBorder.none,
                                ),
                                onChanged: (v) {
                                  setState(() {
                                    _totalPaise = Money.parseRupeesToPaise(v.trim());
                                    _updateMyShareDefault();
                                  });
                                },
                              )
                            else
                              Text(
                                Money.formatPaise(_totalPaise),
                                style: TypeScale.title(t.ink).copyWith(fontSize: 24, fontWeight: FontWeight.w800),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.x3),

                      // Split Mode Selector (Equal vs Custom)
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  _isEqualSplit = true;
                                  _updateMyShareDefault();
                                });
                              },
                              borderRadius: BorderRadius.circular(Space.controlRadius),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: _isEqualSplit ? t.accentTint : t.card,
                                  border: Border.all(color: _isEqualSplit ? t.accent : t.rule),
                                  borderRadius: BorderRadius.circular(Space.controlRadius),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'Split Equally',
                                  style: TypeScale.caption(_isEqualSplit ? t.accent : t.inkSoft).copyWith(
                                    fontWeight: _isEqualSplit ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.x2),
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  _isEqualSplit = false;
                                  _myShareController.clear();
                                  _syncToCustomFriends();
                                });
                              },
                              borderRadius: BorderRadius.circular(Space.controlRadius),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: !_isEqualSplit ? t.accentTint : t.card,
                                  border: Border.all(color: !_isEqualSplit ? t.accent : t.rule),
                                  borderRadius: BorderRadius.circular(Space.controlRadius),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'Custom Share',
                                  style: TypeScale.caption(!_isEqualSplit ? t.accent : t.inkSoft).copyWith(
                                    fontWeight: !_isEqualSplit ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.x4),

                      // Equal Split: People Stepper and names
                      if (_isEqualSplit) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'People total',
                                style: TypeScale.body(t.ink).copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(width: Space.x2),
                            Container(
                              decoration: BoxDecoration(
                                color: t.card,
                                border: Border.all(color: t.rule),
                                borderRadius: BorderRadius.circular(Space.controlRadius),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    padding: const EdgeInsets.all(6),
                                    constraints: const BoxConstraints(),
                                    icon: const Icon(Icons.remove, size: 18),
                                    onPressed: _stepperCount > 2
                                        ? () {
                                            HapticFeedback.selectionClick();
                                            setState(() {
                                              _stepperCount--;
                                              _updateMyShareDefault();
                                            });
                                          }
                                        : null,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: Text(
                                      '$peopleCount ($friendCount friend${friendCount > 1 ? "s" : ""} + You)',
                                      style: TypeScale.caption(t.ink).copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    padding: const EdgeInsets.all(6),
                                    constraints: const BoxConstraints(),
                                    icon: const Icon(Icons.add, size: 18),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _stepperCount = peopleCount + 1;
                                        _updateMyShareDefault();
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.x3),
                        TextField(
                          controller: _friendsController,
                          style: TypeScale.body(t.ink),
                          cursorColor: t.accent,
                          decoration: InputDecoration(
                            labelText: 'Friend names (comma separated)',
                            hintText: 'Rahul, Aman, Sneha, Rohan',
                            prefixIcon: Icon(Icons.people_outline, color: t.inkSoft),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Space.controlRadius)),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(Space.controlRadius),
                              borderSide: BorderSide(color: t.accent),
                            ),
                          ),
                          onChanged: (val) {
                            setState(() {
                              final names = _parsedFriendNames();
                              if (names.isNotEmpty) {
                                _stepperCount = max(2, names.length + 1);
                              }
                              _updateMyShareDefault();
                            });
                          },
                        ),
                      ] else ...[
                        // Custom Split: Per-Friend Amounts
                        Row(
                          children: [
                            Text(
                              'HOW MUCH DOES EACH FRIEND OWE?',
                              style: TypeScale.caption(t.inkSoft).copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: Size.zero,
                              ),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('Add Friend', style: TextStyle(fontSize: 12)),
                              onPressed: () {
                                setState(() {
                                  _customFriends.add(_CustomFriendEntry(
                                    name: 'Friend ${_customFriends.length + 1}',
                                    amountRupees: '',
                                  ));
                                });
                              },
                            ),
                          ],
                        ),
                        if (pastFriends.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final f in pastFriends)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: LedgerChip(
                                      label: f,
                                      selected: _customFriends.any((e) => e.nameController.text.trim().toLowerCase() == f.trim().toLowerCase()),
                                      onTap: () {
                                        setState(() {
                                          final existingIdx = _customFriends.indexWhere(
                                            (e) => e.nameController.text.trim().toLowerCase() == f.trim().toLowerCase(),
                                          );
                                          if (existingIdx != -1) {
                                            if (_customFriends.length > 1) {
                                              _customFriends.removeAt(existingIdx);
                                            }
                                          } else {
                                            if (_customFriends.length == 1 &&
                                                _customFriends[0].nameController.text.startsWith('Friend ')) {
                                              _customFriends[0].nameController.text = f;
                                            } else {
                                              _customFriends.add(_CustomFriendEntry(name: f, amountRupees: ''));
                                            }
                                          }
                                        });
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        for (var i = 0; i < _customFriends.length; i++) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: t.card,
                              border: Border.all(color: t.rule),
                              borderRadius: BorderRadius.circular(Space.controlRadius),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: t.accentTint,
                                  child: Text(
                                    _customFriends[i].nameController.text.trim().isNotEmpty
                                        ? _customFriends[i].nameController.text.trim()[0].toUpperCase()
                                        : '${i + 1}',
                                    style: TypeScale.caption(t.accent).copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _customFriends[i].nameController,
                                    style: TypeScale.body(t.ink).copyWith(fontSize: 14),
                                    cursorColor: t.accent,
                                    decoration: const InputDecoration(
                                      hintText: 'Friend name',
                                      isDense: true,
                                      border: InputBorder.none,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                Container(width: 1, height: 24, color: t.rule),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _customFriends[i].amountController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: TypeScale.body(t.ink).copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                    cursorColor: t.accent,
                                    decoration: const InputDecoration(
                                      prefixText: '₹ ',
                                      hintText: '0',
                                      isDense: true,
                                      border: InputBorder.none,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                if (_customFriends.length > 1)
                                  IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: Icon(Icons.close, size: 18, color: t.inkSoft),
                                    onPressed: () {
                                      setState(() {
                                        final removed = _customFriends.removeAt(i);
                                        removed.dispose();
                                      });
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: Space.x1),
                        // Your personal share override
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: t.accentTint.withValues(alpha: 0.5),
                            border: Border.all(color: t.accent.withValues(alpha: 0.3)),
                            borderRadius: BorderRadius.circular(Space.controlRadius),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.person, size: 18, color: t.accent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Your Share (charged to Today):',
                                      style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      'Total ${Money.formatPaise(_totalPaise)} - Friends ${Money.formatPaise(_computeFriendsTotalPaise())}',
                                      style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 10),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: 85,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _myShareController,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        textAlign: TextAlign.end,
                                        style: TypeScale.body(t.accent).copyWith(fontWeight: FontWeight.w800),
                                        cursorColor: t.accent,
                                        decoration: InputDecoration(
                                          prefixText: '₹ ',
                                          hintText: Money.formatRupeesWithoutSymbol(_computeMySharePaise()),
                                          isDense: true,
                                          border: InputBorder.none,
                                        ),
                                        onChanged: (val) {
                                          if (_customFriends.length == 1) {
                                            final myPaise = Money.parseRupeesToPaise(val.trim());
                                            final friendPaise = max(0, _totalPaise - myPaise);
                                            _customFriends.first.amountController.text =
                                                Money.formatRupeesWithoutSymbol(friendPaise);
                                          }
                                          setState(() {});
                                        },
                                      ),
                                    ),
                                    if (_myShareController.text.trim().isNotEmpty)
                                      InkWell(
                                        onTap: () {
                                          _myShareController.clear();
                                          setState(() {});
                                        },
                                        borderRadius: BorderRadius.circular(10),
                                        child: Padding(
                                          padding: const EdgeInsets.all(2),
                                          child: Icon(Icons.close, size: 14, color: t.inkSoft),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // Quick friend chips
                      if (pastFriends.isNotEmpty) ...[
                        const SizedBox(height: Space.x2),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Text('Quick add:', style: TypeScale.caption(t.inkSoft).copyWith(fontSize: 11)),
                              const SizedBox(width: 6),
                              for (final f in pastFriends)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: LedgerChip(
                                    label: f,
                                    selected: parsedNames.contains(f),
                                    onTap: () => _toggleFriendChip(f),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: Space.x3),

                      // Compact breakdown row
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: t.card,
                                border: Border.all(color: t.rule),
                                borderRadius: BorderRadius.circular(Space.controlRadius),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.person, size: 15, color: t.ink),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'You',
                                      style: TypeScale.caption(t.ink).copyWith(fontWeight: FontWeight.w600),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    Money.formatPaise(mySharePaise),
                                    style: TypeScale.body(t.ink).copyWith(fontWeight: FontWeight.w800, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: t.accentTint,
                                border: Border.all(color: t.accent.withValues(alpha: 0.3)),
                                borderRadius: BorderRadius.circular(Space.controlRadius),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.group, size: 15, color: t.accent),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      _isEqualSplit
                                          ? '$friendCount friend${friendCount > 1 ? "s" : ""}'
                                          : '${_customFriends.length} friend${_customFriends.length > 1 ? "s" : ""}',
                                      style: TypeScale.caption(t.accent).copyWith(fontWeight: FontWeight.w600),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    Money.formatPaise(friendsTotalPaise),
                                    style: TypeScale.body(t.accent).copyWith(fontWeight: FontWeight.w800, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.x3),


                      // Category selection (single-line horizontal scroll)
                      Text(
                        'Category',
                        style: TypeScale.caption(t.inkSoft).copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: Space.x2),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        child: Row(
                          children: [
                            for (var i = 0; i < cats.length; i++) ...[
                              LedgerChip(
                                label: cats[i].name,
                                icon: categoryIcon(cats[i].icon),
                                selected: cats[i].id == _categoryId,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _categoryId = cats[i].id);
                                },
                              ),
                              if (i < cats.length - 1)
                                const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.x3),

                      // Bucket Selector (Daily Allowance vs Outing/Trip)
                      Row(
                        children: [
                          Text(
                            'Record my share in:',
                            style: TypeScale.caption(t.inkSoft).copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 8),
                          LedgerChip(
                            label: 'Daily',
                            selected: _bucket == Bucket.daily,
                            onTap: () => setState(() => _bucket = Bucket.daily),
                          ),
                          const SizedBox(width: 6),
                          LedgerChip(
                            label: 'Outing / Trip',
                            selected: _bucket == Bucket.outing,
                            onTap: () => setState(() => _bucket = Bucket.outing),
                          ),
                        ],
                      ),
                      if (_bucket == Bucket.outing) ...[
                        const SizedBox(height: Space.x2),
                        TextField(
                          controller: _outingTitleController,
                          style: TypeScale.body(t.ink),
                          cursorColor: t.accent,
                          decoration: InputDecoration(
                            labelText: 'Outing / Trip name (optional)',
                            hintText: 'e.g. Coorg Trip, Movie Night',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Space.controlRadius)),
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.x3),

                      // Merchant / Note
                      TextField(
                        controller: _merchantController,
                        style: TypeScale.body(t.ink),
                        cursorColor: t.accent,
                        decoration: InputDecoration(
                          labelText: 'Where or what was this for?',
                          hintText: 'e.g. Swiggy, Canteen bill, Cab share',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Space.controlRadius)),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(Space.controlRadius),
                            borderSide: BorderSide(color: t.accent),
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.x6),

                      // Action Button
                      PrimaryButton(
                        label: 'Record ${Money.formatPaise(mySharePaise)} to ${_bucket == Bucket.outing ? "Outings" : "Today"} & ${Money.formatPaise(friendsTotalPaise)} to Splits',
                        onPressed: _totalPaise > 0 ? _submit : null,
                      ),
                      const SizedBox(height: Space.x2),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
