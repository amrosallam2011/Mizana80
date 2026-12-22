import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';
import '../../main.dart';
import '../transactions/entry_sheet.dart';
import 'reconcile.dart';
import 'statement_screen.dart';
import '../transactions/history_screen.dart';

const _palette = [
  0xFF0B1F3A, 0xFF0F8A66, 0xFFC9A55C, 0xFFB3261E,
  0xFF5B6EE1, 0xFF8E44AD, 0xFFE67E22, 0xFF607D8B,
];
const _icons = <String, IconData>{
  'wallet': Icons.account_balance_wallet_outlined,
  'bank': Icons.account_balance_outlined,
  'savings': Icons.savings_outlined,
  'card': Icons.credit_card,
  'home': Icons.home_outlined,
  'car': Icons.directions_car_outlined,
  'travel': Icons.flight_outlined,
  'gift': Icons.card_giftcard,
};

const _types = [
  'cash', 'bank', 'savings', 'credit_card',
  'debit_card', 'digital_wallet', 'investment', 'loan', 'custom',
];

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});
  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  final _repo = LedgerRepository(Supabase.instance.client);
  bool _archived = false;
  late Future<List<Map<String, dynamic>>> _rows = _repo.balances();

  void _reload() => setState(() {
        _rows = _repo.balances(archived: _archived);
      });

  Future<void> _toggle(String id) async {
    try {
      await _repo.setArchived(id, !_archived);
      if (mounted) _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('failed'))));
    }
  }

  Future<void> _edit(Map<String, dynamic> r) async {
    final name = TextEditingController(text: r['name']);
    final desc = TextEditingController(text: r['description']);
    int? color = r['color'];
    String? icon = r['icon'];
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
              TextField(
                  controller: desc,
                  maxLength: 200,
                  decoration: InputDecoration(labelText: c.tr('description'))),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final v in _palette)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setD(() => color = v),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: Color(v),
                      child: color == v
                          ? const Icon(Icons.check, size: 16, color: Colors.white)
                          : null,
                    ),
                  ),
              ]),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in _icons.entries)
                  ChoiceChip(
                    label: Icon(e.value, size: 18, semanticLabel: e.key),
                    selected: icon == e.key,
                    onSelected: (_) => setD(() => icon = e.key),
                  ),
              ]),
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
      await _repo.updateAccount(
          r['id'], name.text.trim(), desc.text.trim(), color, icon);
      if (mounted) _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('failed'))));
    }
  }

  Future<void> _reconcile(Map<String, dynamic> r) async {
    final result = await reconcileAccount(context, _repo, r);
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr(result ? 'done' : 'failed'))));
    if (result) _reload();
  }

  Future<void> _add() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewAccount(_repo),
    );
    if (saved == true && mounted) _reload();
  }

  Widget _money(int value, String currency, [TextStyle? style]) =>
      Text(formatMinor(value, currency),
          textDirection: TextDirection.ltr, style: style);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(context.tr('accounts')),
          actions: [
            const LanguageButton(),
            IconButton(
              tooltip: context.tr('history'),
              icon: const Icon(Icons.receipt_long),
              onPressed: () async {
                await Navigator.push(context,
                    MaterialPageRoute(builder: (_) => HistoryScreen(_repo)));
                if (mounted) _reload();
              },
            ),
            IconButton(
              tooltip: context.tr('statement'),
              icon: const Icon(Icons.description_outlined),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => StatementScreen(_repo))),
            ),
            IconButton(
              tooltip: context.tr('add'),
              icon: const Icon(Icons.add_card),
              onPressed: _add,
            ),
            IconButton(
              tooltip: context.tr('signOut'),
              icon: const Icon(Icons.logout),
              onPressed: () => Supabase.instance.client.auth.signOut(),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            final saved = await showModalBottomSheet<bool>(
              context: context,
              isScrollControlled: true,
              builder: (_) => EntrySheet(_repo),
            );
            if (saved == true && mounted) _reload();
          },
          icon: const Icon(Icons.add),
          label: Text(context.tr('quick')),
        ),
        body: Column(children: [
          SwitchListTile(
            title: Text(context.tr('archived')),
            value: _archived,
            onChanged: (v) {
              _archived = v;
              _reload();
            },
          ),
          Expanded(
            child: FutureBuilder(
              future: _rows,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(
                    child: TextButton.icon(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                      label: Text(context.tr('failed')),
                    ),
                  );
                }
                final rows = snap.data!;
                if (rows.isEmpty) {
                  return Center(child: Text(context.tr('empty')));
                }
                final totals = <String, int>{};
                for (final r in rows) {
                  totals.update(r['currency'], (v) => v + r['balance'] as int,
                      ifAbsent: () => r['balance']);
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    Card(
                      color: navy,
                      margin: const EdgeInsets.all(16),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(children: [
                          for (final t in totals.entries)
                            _money(
                                t.value,
                                t.key,
                                const TextStyle(
                                    color: gold,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700)),
                        ]),
                      ),
                    ),
                    for (final r in rows)
                      ListTile(
                        title: Text(r['name']),
                        leading: CircleAvatar(
                          backgroundColor:
                              r['color'] == null ? null : Color(r['color']),
                          child: Icon(
                            _icons[r['icon']] ??
                                Icons.account_balance_wallet_outlined,
                            color: r['color'] == null ? null : Colors.white,
                          ),
                        ),
                        subtitle: Text([
                          context.tr(r['type']),
                          if (r['household_id'] != null) context.tr('household'),
                          if (r['description'] != null) r['description'],
                        ].join(' · ')),
                        onTap: _archived ? null : () => _edit(r),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          _money(r['balance'], r['currency']),
                          if (!_archived)
                            IconButton(
                              tooltip: context.tr('reconcileAcc'),
                              icon: const Icon(Icons.fact_check_outlined),
                              onPressed: () => _reconcile(r),
                            ),
                          IconButton(
                            tooltip: context
                                .tr(_archived ? 'restore' : 'archive'),
                            icon: Icon(_archived
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined),
                            onPressed: () => _toggle(r['id']),
                          ),
                        ]),
                      ),
                  ],
                );
              },
            ),
          ),
        ]),
      );
}

class _NewAccount extends StatefulWidget {
  const _NewAccount(this.repo);
  final LedgerRepository repo;
  @override
  State<_NewAccount> createState() => _NewAccountState();
}

class _NewAccountState extends State<_NewAccount> {
  final _id = const Uuid().v4(); // reused on retry
  final _name = TextEditingController();
  final _opening = TextEditingController(text: '0');
  String _type = 'cash', _currency = 'USD';
  bool _busy = false, _failed = false;

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (_name.text.trim().isEmpty) throw const FormatException();
      var opening = parseMinor(_opening.text, _currency);
      if (_type == 'credit_card' || _type == 'loan') opening = -opening;
      await widget.repo.createAccount(
          _id, _name.text.trim(), _type, _currency, opening);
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

  DropdownButtonFormField<String> _pick(String label, String value,
          List<String> items, void Function(String) set,
          {bool translate = false}) =>
      DropdownButtonFormField(
        initialValue: value,
        decoration: InputDecoration(labelText: context.tr(label)),
        items: [
          for (final i in items)
            DropdownMenuItem(
                value: i, child: Text(translate ? context.tr(i) : i)),
        ],
        onChanged: (v) => setState(() => set(v!)),
      );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          TextField(
              controller: _name,
              decoration: InputDecoration(labelText: context.tr('name'))),
          _pick('type', _type, _types, (v) => _type = v, translate: true),
          _pick(
              'currency',
              _currency,
              const ['USD', 'EUR', 'GBP', 'SAR', 'AED', 'EGP', 'KWD', 'JOD'],
              (v) => _currency = v),
          TextField(
            controller: _opening,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: context
                    .tr(_type == 'credit_card' || _type == 'loan'
                        ? 'owed'
                        : 'opening')),
          ),
          if (_failed) Text(context.tr('failed')),
          FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(context.tr('save'))),
        ]),
      );
}
