import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';
import '../../main.dart';

typedef _Rows = List<Map<String, dynamic>>;

class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key});
  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  final _repo = LedgerRepository(Supabase.instance.client);
  late Future<List<_Rows>> _data = _load();

  Future<List<_Rows>> _load() => Future.wait([_repo.goals(), _repo.balances()]);

  void _reload() => setState(() => _data = _load());

  void _failed() => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(context.tr('failed'))));

  Future<void> _add(_Rows accounts) async {
    final name = TextEditingController(), target = TextEditingController();
    String account = accounts.first['id'];
    DateTime? due;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
              TextField(
                  controller: name,
                  autofocus: true,
                  decoration: InputDecoration(labelText: c.tr('name'))),
              DropdownButtonFormField<String>(
                initialValue: account,
                isExpanded: true,
                decoration: InputDecoration(labelText: c.tr('account')),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                        value: a['id'] as String,
                        child: Text('${a['name']} (${a['currency']})')),
                ],
                onChanged: (v) => setD(() => account = v!),
              ),
              TextField(
                controller: target,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: c.tr('target')),
              ),
              TextButton.icon(
                icon: const Icon(Icons.event),
                label: Text(due == null
                    ? c.tr('dueBy')
                    : MaterialLocalizations.of(c).formatMediumDate(due!)),
                onPressed: () async {
                  final d = await showDatePicker(
                      context: c,
                      initialDate: DateTime.now(),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 7300)));
                  if (d != null) setD(() => due = d);
                },
              ),
              Text(c.tr('goalHint'), style: Theme.of(c).textTheme.bodySmall),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(c.tr('cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(c.tr('saveProfile'))),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      final cur = accounts.firstWhere((a) => a['id'] == account)['currency'];
      final amount = parseMinor(target.text, cur);
      if (amount <= 0) throw const FormatException();
      await _repo.addGoal(name.text.trim(), account, amount, due);
    } catch (_) {
      if (mounted) _failed();
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('goals'))),
        body: FutureBuilder(
          future: _data,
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
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final [goals, accounts] = snap.data!;
            return Scaffold(
              floatingActionButton: accounts.isEmpty
                  ? null
                  : FloatingActionButton(
                      tooltip: context.tr('addNew'),
                      child: const Icon(Icons.add),
                      onPressed: () => _add(accounts),
                    ),
              body: goals.isEmpty
                  ? Center(child: Text(context.tr('noGoals')))
                  : ListView(children: [
                      for (final g in goals)
                        Builder(builder: (context) {
                          final a = accounts.firstWhere(
                              (a) => a['id'] == g['account_id'],
                              orElse: () => {});
                          final cur = a['currency'] as String? ?? '';
                          final saved = (a['balance'] ?? 0) as int;
                          final target = g['target'] as int;
                          return ListTile(
                            title: Text(g['name']),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    LinearProgressIndicator(
                                      semanticsLabel: g['name'],
                                      semanticsValue: '${saved * 100 ~/ target}%',
                                      value: (saved / target).clamp(0.0, 1.0).toDouble(),
                                      minHeight: 8,
                                      borderRadius: BorderRadius.circular(4),
                                      color: emerald,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${formatMinor(saved, cur)} / ${formatMinor(target, cur)} · ${saved * 100 ~/ target}%'
                                      '${g['due_on'] != null ? '\n${context.tr('dueBy')} ${g['due_on']}' : ''}',
                                      textDirection: TextDirection.ltr,
                                    ),
                                  ]),
                            ),
                            trailing: IconButton(
                              tooltip: context.tr('delete'),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                try {
                                  await _repo.deleteGoal(g['id']);
                                } catch (_) {
                                  if (mounted) _failed();
                                }
                                if (mounted) _reload();
                              },
                            ),
                          );
                        }),
                    ]),
            );
          },
        ),
      );
}
