import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

/// Brings an account's recorded balance in line with a counted or statement
/// balance by posting the difference as an adjustment. An adjustment is never
/// income or expense, so reports are unaffected.
///
/// For credit cards and loans, enter the amount owed (a positive number).
/// Returns null if cancelled, true if saved (or already matching), false on error.
Future<bool?> reconcileAccount(BuildContext context, LedgerRepository repo,
    Map<String, dynamic> account) async {
  final cur = account['currency'] as String;
  final liability =
      account['type'] == 'credit_card' || account['type'] == 'loan';
  final note = context.tr('reconcileAcc');
  final ctl = TextEditingController();
  final text = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(c.tr('reconcileAcc')),
      content: TextField(
        controller: ctl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
            labelText: '${c.tr(liability ? 'owed' : 'counted')} ($cur)'),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: Text(c.tr('cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(c, ctl.text),
            child: Text(c.tr('saveProfile'))),
      ],
    ),
  );
  if (text == null) return null;
  try {
    final entered = parseMinor(text, cur);
    final diff = (liability ? -entered : entered) - (account['balance'] as int);
    if (diff != 0) {
      await repo.post(
        key: const Uuid().v4(),
        kind: TxnKind.adjustment,
        accountId: account['id'],
        amount: diff,
        date: DateTime.now(),
        note: note,
      );
    }
    return true;
  } catch (_) {
    return false;
  }
}
