import 'package:flutter/material.dart';

import '../../core/strings.dart';

const paymentMethods = [
  'cash', 'card', 'bank_transfer', 'digital_wallet', 'other',
];

/// Expenses get a merchant and payment method; income gets a source.
class DetailFields extends StatelessWidget {
  const DetailFields({
    super.key,
    required this.expense,
    required this.income,
    required this.merchant,
    required this.source,
    required this.method,
    required this.onMethod,
  });
  final bool expense, income;
  final TextEditingController merchant, source;
  final String? method;
  final ValueChanged<String?> onMethod;

  @override
  Widget build(BuildContext context) {
    if (!expense && !income) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
      if (expense) ...[
        TextField(
          controller: merchant,
          maxLength: 80,
          decoration: InputDecoration(labelText: context.tr('merchant')),
        ),
        DropdownButtonFormField<String?>(
          initialValue: method,
          isExpanded: true,
          decoration: InputDecoration(labelText: context.tr('method')),
          items: [
            DropdownMenuItem(value: null, child: Text(context.tr('noParent'))),
            for (final m in paymentMethods)
              DropdownMenuItem(value: m, child: Text(context.tr('pm_$m'))),
          ],
          onChanged: onMethod,
        ),
      ],
      if (income)
        TextField(
          controller: source,
          maxLength: 80,
          decoration: InputDecoration(labelText: context.tr('source')),
        ),
    ]);
  }
}
