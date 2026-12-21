import 'package:flutter/material.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';
import '../accounts/reconcile.dart';
import '../transactions/entry_sheet.dart';
import '../transactions/history_screen.dart';

/// Withdrawals and deposits are internal transfers, so they never count as
/// income or expense. Only "Spend cash" records an expense.
class CashScreen extends StatefulWidget {
  const CashScreen(this.repo, {super.key});
  final LedgerRepository repo;
  @override
  State<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends State<CashScreen> {
  late Future<List<Map<String, dynamic>>> _wallets = _load();

  Future<List<Map<String, dynamic>>> _load() async => [
        for (final a in await widget.repo.balances())
          if (a['type'] == 'cash') a,
      ];

  void _reload() => setState(() => _wallets = _load());

  void _say(String key) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(context.tr(key))));

  Future<void> _entry(TxnKind kind, String flow) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          EntrySheet(widget.repo, preset: kind, flow: flow),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _count(Map<String, dynamic> wallet) async {
    final result = await reconcileAccount(context, widget.repo, wallet);
    if (!mounted || result == null) return;
    _say(result ? 'done' : 'failed');
    if (result) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('cashTitle')), actions: [
          IconButton(
            tooltip: context.tr('history'),
            icon: const Icon(Icons.receipt_long),
            onPressed: () async {
              final wallets = await _wallets;
              if (!mounted || wallets.isEmpty) return;
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => HistoryScreen(widget.repo,
                      accountIds: [for (final w in wallets) w['id'] as String]),
                ),
              );
              if (mounted) _reload();
            },
          ),
        ]),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonal(
                  onPressed: () => _entry(TxnKind.transfer, 'withdraw'),
                  child: Text(context.tr('withdraw'))),
              FilledButton.tonal(
                  onPressed: () => _entry(TxnKind.transfer, 'deposit'),
                  child: Text(context.tr('deposit'))),
              FilledButton.tonal(
                  onPressed: () => _entry(TxnKind.expense, 'spend'),
                  child: Text(context.tr('spendCash'))),
            ]),
          ),
          Expanded(
            child: FutureBuilder(
              future: _wallets,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: TextButton.icon(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                      label: Text(context.tr('failed')),
                    ),
                  );
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.data!.isEmpty) {
                  return Center(child: Text(context.tr('empty')));
                }
                return ListView(children: [
                  for (final w in snap.data!)
                    ListTile(
                      title: Text(w['name']),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(formatMinor(w['balance'], w['currency']),
                            textDirection: TextDirection.ltr),
                        IconButton(
                          tooltip: context.tr('reconcile'),
                          icon: const Icon(Icons.fact_check_outlined),
                          onPressed: () => _count(w),
                        ),
                      ]),
                    ),
                ]);
              },
            ),
          ),
        ]),
      );
}
