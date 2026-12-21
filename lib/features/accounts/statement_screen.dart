import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

class StatementScreen extends StatefulWidget {
  const StatementScreen(this.repo, {super.key});
  final LedgerRepository repo;
  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  late final _accounts = widget.repo.balances();
  String? _account;
  late DateTimeRange _range = DateTimeRange(
      start: DateTime(DateTime.now().year, DateTime.now().month),
      end: DateTime.now());
  Future<(int, List<Map<String, dynamic>>)>? _statement;

  void _load(String id) => setState(() {
        _account = id;
        _statement = (() async => (
              await widget.repo.openingBalance(id, _range.start),
              await widget.repo.statementRows(id, _range.start, _range.end),
            ))();
      });

  String _csv(int opening, List<Map<String, dynamic>> rows, String cur) {
    var balance = opening;
    final lines = ['date,type,category,note,amount,balance'];
    String signed(int v) => '${v < 0 ? '-' : ''}${minorToPlain(v, cur)}';
    String q(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    for (final r in rows) {
      balance += r['amount'] as int;
      lines.add([
        r['occurred_on'],
        r['kind'],
        q(r['category']),
        q(r['note']),
        signed(r['amount']),
        signed(balance),
      ].join(','));
    }
    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('statement'))),
      body: FutureBuilder(
        future: _accounts,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(context.tr('failed')));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final accounts = snap.data!;
          if (accounts.isEmpty) return Center(child: Text(context.tr('needAccount')));
          final cur = accounts.firstWhere((a) => a['id'] == _account,
              orElse: () => accounts.first)['currency'] as String;
          return ListView(padding: const EdgeInsets.all(16), children: [
            DropdownButtonFormField<String>(
              initialValue: _account,
              isExpanded: true,
              decoration: InputDecoration(labelText: context.tr('account')),
              items: [
                for (final a in accounts)
                  DropdownMenuItem(
                      value: a['id'] as String,
                      child: Text('${a['name']} (${a['currency']})')),
              ],
              onChanged: (v) => _load(v!),
            ),
            TextButton.icon(
              icon: const Icon(Icons.date_range),
              label: Text(
                  '${l10n.formatShortDate(_range.start)} – ${l10n.formatShortDate(_range.end)}'),
              onPressed: () async {
                final r = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                    initialDateRange: _range);
                if (r == null) return;
                _range = r;
                _load(_account ?? accounts.first['id']);
              },
            ),
            if (_statement != null)
              FutureBuilder(
                future: _statement,
                builder: (context, s) {
                  if (s.hasError) return Text(context.tr('failed'));
                  if (!s.hasData) return const LinearProgressIndicator();
                  final (opening, rows) = s.data!;
                  var balance = opening;
                  Widget money(int v, [TextStyle? style]) => Text(
                      formatMinor(v, cur),
                      textDirection: TextDirection.ltr,
                      style: style);
                  return Column(children: [
                    ListTile(
                        title: Text(context.tr('openingBal')),
                        trailing: money(opening)),
                    for (final r in rows)
                      Builder(builder: (context) {
                        balance += r['amount'] as int;
                        return ListTile(
                          dense: true,
                          title: Text(r['category'] != null
                              ? context.category(r['category'])
                              : context.tr(r['kind'])),
                          subtitle: Text(
                              '${r['occurred_on']}${r['note'] != null ? '\n${r['note']}' : ''}'),
                          trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                money(r['amount']),
                                money(balance,
                                    Theme.of(context).textTheme.bodySmall),
                              ]),
                        );
                      }),
                    ListTile(
                        title: Text(context.tr('closingBal'),
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        trailing: money(balance,
                            const TextStyle(fontWeight: FontWeight.w700))),
                    TextButton.icon(
                      icon: const Icon(Icons.copy),
                      label: Text(context.tr('copyCsv')),
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: _csv(opening, rows, cur)));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(context.tr('copied'))));
                        }
                      },
                    ),
                  ]);
                },
              ),
          ]);
        },
      ),
    );
  }
}
