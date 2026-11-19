import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/money.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';

class AmountValue {
  const AmountValue({
    required this.rupeeDigits,
    required this.paise,
    this.isDecimalMode = false,
    this.decimalDigits = '',
  });

  final String rupeeDigits;
  final int paise;
  final bool isDecimalMode;
  final String decimalDigits;

  int get paiseTotal {
    if (isDecimalMode) {
      final safePaise = decimalDigits.isEmpty
          ? 0
          : decimalDigits.length == 1
              ? (int.tryParse(decimalDigits) ?? 0) * 10
              : (int.tryParse(decimalDigits.substring(0, 2)) ?? 0);
      return Money.fromDigitsAndPaise(rupeeDigits, safePaise);
    }
    return Money.fromDigitsAndPaise(rupeeDigits, paise);
  }

  static AmountValue fromPaise(int paise) {
    final rem = paise % 100;
    return AmountValue(
      rupeeDigits: '${paise ~/ 100}',
      paise: rem,
      isDecimalMode: rem > 0,
      decimalDigits: rem > 0 ? rem.toString().padLeft(2, '0') : '',
    );
  }
}

class AmountDisplay extends StatelessWidget {
  const AmountDisplay({super.key, required this.value, this.large = true});
  final AmountValue value;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final rupees = int.tryParse(value.rupeeDigits) ?? 0;
    final grouped = Money.groupRupees(rupees);
    final String paiseStr;
    if (value.isDecimalMode) {
      if (value.decimalDigits.isEmpty) {
        paiseStr = '00';
      } else if (value.decimalDigits.length == 1) {
        paiseStr = '${value.decimalDigits}0';
      } else {
        paiseStr = value.decimalDigits.substring(0, 2);
      }
    } else {
      paiseStr = value.paise.toString().padLeft(2, '0');
    }
    final text = '₹$grouped.$paiseStr';
    return Semantics(
      liveRegion: true,
      value: Money.spokenRupees(value.paiseTotal),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          style: large ? TypeScale.figure(t.ink) : TypeScale.title(t.ink),
        ),
      ),
    );
  }
}

class AmountPad extends StatelessWidget {
  const AmountPad({
    super.key,
    required this.value,
    required this.onChanged,
    this.clearOnFirstDigit = false,
    this.onFirstDigitCleared,
  });

  final AmountValue value;
  final ValueChanged<AmountValue> onChanged;
  final bool clearOnFirstDigit;
  final VoidCallback? onFirstDigitCleared;

  void _digit(String d) {
    HapticFeedback.selectionClick();
    if (clearOnFirstDigit) {
      onFirstDigitCleared?.call();
      onChanged(AmountValue(rupeeDigits: d, paise: 0, isDecimalMode: false, decimalDigits: ''));
      return;
    }

    if (value.isDecimalMode) {
      if (value.decimalDigits.length >= 2) return;
      final newDecimal = value.decimalDigits + d;
      final p = newDecimal.length == 1 ? (int.tryParse(newDecimal) ?? 0) * 10 : (int.tryParse(newDecimal) ?? 0);
      onChanged(AmountValue(
        rupeeDigits: value.rupeeDigits,
        paise: p,
        isDecimalMode: true,
        decimalDigits: newDecimal,
      ));
      return;
    }

    var digits = value.rupeeDigits;
    if (digits.length >= 7) return;
    if (digits == '0') {
      digits = d;
    } else {
      digits = digits + d;
    }
    onChanged(AmountValue(
      rupeeDigits: digits,
      paise: value.paise,
      isDecimalMode: false,
      decimalDigits: '',
    ));
  }

  void _decimalPoint() {
    HapticFeedback.selectionClick();
    if (clearOnFirstDigit) {
      onFirstDigitCleared?.call();
      onChanged(const AmountValue(
        rupeeDigits: '0',
        paise: 0,
        isDecimalMode: true,
        decimalDigits: '',
      ));
      return;
    }
    onChanged(AmountValue(
      rupeeDigits: value.rupeeDigits,
      paise: value.paise,
      isDecimalMode: true,
      decimalDigits: value.decimalDigits,
    ));
  }

  void _backspace() {
    HapticFeedback.selectionClick();
    if (clearOnFirstDigit) {
      onFirstDigitCleared?.call();
      onChanged(const AmountValue(rupeeDigits: '0', paise: 0));
      return;
    }

    if (value.isDecimalMode) {
      if (value.decimalDigits.isNotEmpty) {
        final newDec = value.decimalDigits.substring(0, value.decimalDigits.length - 1);
        final p = newDec.isEmpty ? 0 : (newDec.length == 1 ? (int.tryParse(newDec) ?? 0) * 10 : (int.tryParse(newDec) ?? 0));
        onChanged(AmountValue(
          rupeeDigits: value.rupeeDigits,
          paise: p,
          isDecimalMode: true,
          decimalDigits: newDec,
        ));
      } else {
        // Exit decimal mode back to rupees
        onChanged(AmountValue(
          rupeeDigits: value.rupeeDigits,
          paise: 0,
          isDecimalMode: false,
          decimalDigits: '',
        ));
      }
      return;
    }

    if (value.rupeeDigits.length <= 1) {
      onChanged(const AmountValue(rupeeDigits: '0', paise: 0));
      return;
    }
    onChanged(AmountValue(
      rupeeDigits: value.rupeeDigits.substring(0, value.rupeeDigits.length - 1),
      paise: 0,
      isDecimalMode: false,
      decimalDigits: '',
    ));
  }

  void _addQuick(int addRupees) {
    HapticFeedback.selectionClick();
    final cleared = clearOnFirstDigit;
    onFirstDigitCleared?.call();
    final current = int.tryParse(value.rupeeDigits) ?? 0;
    final updated = current + addRupees;
    if (updated > 999999) return;
    onChanged(AmountValue(
      rupeeDigits: '$updated',
      paise: cleared ? 0 : value.paise,
      isDecimalMode: false,
      decimalDigits: '',
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = TokenScope.of(context);
    final quickPresets = [10, 20, 50, 100];
    final keys = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', '⌫'],
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              for (final p in quickPresets)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        side: BorderSide(color: t.rule),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        backgroundColor: t.card,
                        foregroundColor: t.inkSoft,
                      ),
                      onPressed: () => _addQuick(p),
                      child: Text('+₹$p', style: TypeScale.caption(t.inkSoft).copyWith(fontWeight: FontWeight.w500)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final row in keys)
          Row(
            children: [
              for (final k in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: _Key(
                      label: k,
                      color: t.ink,
                      soft: t.inkSoft,
                      tint: t.accentTint,
                      onTap: k == '.'
                          ? _decimalPoint
                          : k == '⌫'
                              ? _backspace
                              : () => _digit(k),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    required this.color,
    required this.soft,
    required this.tint,
    required this.onTap,
  });

  final String label;
  final Color color;
  final Color soft;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Space.controlRadius),
        splashColor: tint,
        child: SizedBox(
          height: 52,
          child: Center(
            child: Text(
              label,
              style: TypeScale.heading(label == '⌫' ? soft : color).copyWith(fontSize: 22),
            ),
          ),
        ),
      ),
    );
  }
}
