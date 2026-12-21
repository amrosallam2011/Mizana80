import 'package:flutter/material.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

/// Returns the parts as (minor units, category id), or null when cancelled.
class SplitDialog extends StatefulWidget {
  const SplitDialog(this.currency, this.categories, {super.key});
  final String currency;
  final List<Map<String, dynamic>> categories; // expense categories only
  @override
  State<SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<SplitDialog> {
  final _amounts = [TextEditingController(), TextEditingController()];
  final _picked = <String?>[null, null];
  bool _invalid = false;

  @override
  void dispose() {
    for (final c in _amounts) {
      c.dispose();
    }
    super.dispose();
  }

  /// Sum of the parts that parse; blank or invalid rows count as zero.
  int get _total => _amounts.fold(0, (sum, c) {
        try {
          return sum + parseMinor(c.text, widget.currency);
        } catch (_) {
          return sum;
        }
      });

  void _use() {
    final parts = <(int, String?)>[];
    try {
      for (var i = 0; i < _amounts.length; i++) {
        if (_amounts[i].text.trim().isEmpty) continue;
        final amount = parseMinor(_amounts[i].text, widget.currency);
        if (amount <= 0) throw const FormatException();
        parts.add((amount, _picked[i]));
      }
    } catch (_) {
      return setState(() => _invalid = true);
    }
    if (parts.length < 2) return setState(() => _invalid = true);
    Navigator.pop(context, parts);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(context.tr('split')),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
              for (var i = 0; i < _amounts.length; i++)
                Row(spacing: 8, children: [
                  Expanded(
                    child: TextField(
                      controller: _amounts[i],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() => _invalid = false),
                      decoration: InputDecoration(
                          labelText:
                              '${context.tr('amount')} (${widget.currency})'),
                    ),
                  ),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _picked[i],
                      isExpanded: true,
                      decoration:
                          InputDecoration(labelText: context.tr('category')),
                      items: [
                        for (final c in widget.categories)
                          DropdownMenuItem(
                              value: c['id'] as String,
                              child: Text(context.category(c['name']))),
                      ],
                      onChanged: (v) => _picked[i] = v,
                    ),
                  ),
                ]),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(context.tr('addPart')),
                  onPressed: _amounts.length >= 20
                      ? null
                      : () => setState(() {
                            _amounts.add(TextEditingController());
                            _picked.add(null);
                          }),
                ),
              ),
              Text(
                '${context.tr('total')}: ${formatMinor(_total, widget.currency)}',
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (_invalid) Text(context.tr('splitHint')),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('cancel'))),
          FilledButton(onPressed: _use, child: Text(context.tr('use'))),
        ],
      );
}
