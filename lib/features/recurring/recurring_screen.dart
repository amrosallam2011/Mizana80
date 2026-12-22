import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

typedef _Rows = List<Map<String, dynamic>>;

class RecurringScreen extends StatefulWidget {
  const RecurringScreen({super.key});
  @override
  State<RecurringScreen> createState() => _RecurringScreenState();
}

class _RecurringScreenState extends State<RecurringScreen> {
  final _repo = LedgerRepository(Supabase.instance.client);
  late Future<List<_Rows>> _data = _load();

  Future<List<_Rows>> _load() async {
    await _repo.runRecurring();
    return Future.wait([_repo.rules(), _repo.balances()]);
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _change(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.tr('failed'))));
      }
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('recurring'))),
        floatingActionButton: FloatingActionButton(
          tooltip: context.tr('addNew'),
          child: const Icon(Icons.add),
          onPressed: () async {
            final saved = await showModalBottomSheet<bool>(
              context: context,
              isScrollControlled: true,
              builder: (_) => _RuleSheet(_repo),
            );
            if (saved == true && mounted) _reload();
          },
        ),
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
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final [rules, accounts] = snap.data!;
            if (rules.isEmpty) {
              return Center(child: Text(context.tr('noRules')));
            }
            return ListView(children: [
              for (final r in rules)
                Builder(builder: (context) {
                  final a = accounts.firstWhere((a) => a['id'] == r['account_id'],
                      orElse: () => {});
                  return ListTile(
                    title: Text(
                        '${context.tr(r['kind'])} · ${formatMinor(r['amount'], a['currency'] ?? '')}',
                        textDirection: TextDirection.ltr),
                    subtitle: Text([
                      a['name'] ?? '',
                      '${context.tr(r['every'])} · ${r['start_on']}',
                      if (r['note'] != null) r['note'],
                      if (r['last_error'] != null) context.tr('paused'),
                    ].join('\n')),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Switch(
                        value: r['active'],
                        onChanged: (v) =>
                            _change(() => _repo.setRuleActive(r['id'], v)),
                      ),
                      IconButton(
                        tooltip: context.tr('delete'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _change(() => _repo.deleteRule(r['id'])),
                      ),
                    ]),
                  );
                }),
            ]);
          },
        ),
      );
}

class _RuleSheet extends StatefulWidget {
  const _RuleSheet(this.repo);
  final LedgerRepository repo;
  @override
  State<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends State<_RuleSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late final _data =
      Future.wait([widget.repo.balances(), widget.repo.categories()]);
  String _kind = 'expense', _every = 'month';
  String? _account, _category;
  DateTime _start = DateTime.now();
  bool _busy = false, _failed = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(_Rows accounts) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final a = accounts.firstWhere((a) => a['id'] == _account,
          orElse: () => accounts.first);
      final amount = parseMinor(_amount.text, a['currency']);
      if (amount <= 0) throw const FormatException();
      final note = _note.text.trim();
      await widget.repo.addRule(_kind, a['id'], amount, _category,
          note.isEmpty ? null : note, _every, _start);
      await widget.repo.runRecurring();
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) return Text(context.tr('failed'));
            if (!snap.hasData) return const LinearProgressIndicator();
            final accounts = snap.data![0];
            if (accounts.isEmpty) return Text(context.tr('needAccount'));
            final cur = accounts
                .firstWhere((a) => a['id'] == _account,
                    orElse: () => accounts.first)['currency'];
            return SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                SegmentedButton<String>(
                  segments: [
                    for (final k in ['expense', 'income'])
                      ButtonSegment(value: k, label: Text(context.tr(k))),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (s) => setState(() {
                    _kind = s.first;
                    _category = null;
                  }),
                ),
                TextField(
                  controller: _amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: '${context.tr('amount')} ($cur)'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _account ?? accounts.first['id'],
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('account')),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                          value: a['id'] as String,
                          child: Text('${a['name']} (${a['currency']})')),
                  ],
                  onChanged: (v) => setState(() => _account = v),
                ),
                DropdownButtonFormField<String>(
                  key: ValueKey(_kind),
                  initialValue: _category,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('category')),
                  items: [
                    for (final c in snap.data![1])
                      if (c['kind'] == _kind)
                        DropdownMenuItem(
                            value: c['id'] as String,
                            child: Text(context.category(c['name']))),
                  ],
                  onChanged: (v) => _category = v,
                ),
                DropdownButtonFormField<String>(
                  initialValue: _every,
                  decoration: InputDecoration(labelText: context.tr('every')),
                  items: [
                    for (final e in ['week', 'month', 'year'])
                      DropdownMenuItem(value: e, child: Text(context.tr(e))),
                  ],
                  onChanged: (v) => _every = v!,
                ),
                TextField(
                    controller: _note,
                    decoration: InputDecoration(labelText: context.tr('note'))),
                TextButton.icon(
                  icon: const Icon(Icons.calendar_today),
                  label: Text(
                      MaterialLocalizations.of(context).formatMediumDate(_start)),
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: context,
                        initialDate: _start,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now().add(const Duration(days: 3650)));
                    if (d != null && mounted) setState(() => _start = d);
                  },
                ),
                if (_failed) Text(context.tr('failed')),
                FilledButton(
                    onPressed: _busy ? null : () => _save(accounts),
                    child: Text(context.tr('saveEntry'))),
              ]),
            );
          },
        ),
      );
}
