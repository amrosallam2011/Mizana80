import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';
import 'detail_fields.dart';
import 'split_dialog.dart';

typedef Row_ = Map<String, dynamic>;

class EntrySheet extends StatefulWidget {
  const EntrySheet(this.repo,
      {super.key, this.preset, this.flow, this.copyOf});
  final LedgerRepository repo;
  final Map<String, dynamic>? copyOf; // a history row to duplicate
  final TxnKind? preset;
  final String? flow; // 'withdraw', 'deposit' or 'spend' limits the accounts
  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  final _key = const Uuid().v4(); // reused on retry
  final _amount = TextEditingController();
  final _received = TextEditingController();
  final _fee = TextEditingController();
  final _note = TextEditingController();
  final _tags = TextEditingController();
  final _merchant = TextEditingController();
  final _source = TextEditingController();
  String? _method;
  String? _member;
  bool _shared = false;

  Future<List<List<Row_>>> _fetch() => Future.wait([
        widget.repo.balances(),
        widget.repo.categories(),
        widget.repo.members(),
      ]);
  late Future<List<List<Row_>>> _data = _fetch();

  List<(int, String?)>? _parts; // set when the expense is split

  Future<void> _split(String currency, List<Row_> cats) async {
    final parts = await showDialog<List<(int, String?)>>(
      context: context,
      builder: (_) => SplitDialog(
          currency, [for (final c in cats) if (c['kind'] == 'expense') c]),
    );
    if (parts == null || !mounted) return;
    setState(() {
      _parts = parts;
      _amount.text =
          minorToPlain(parts.fold(0, (s, p) => s + p.$1), currency);
    });
  }

  /// Queued right behind the post, so it also works offline.
  Future<void> _applyMember(bool transfer) async {
    final shared = _kind == TxnKind.expense && _shared;
    final member = transfer ? null : _member;
    if (member != null || shared) {
      await widget.repo.setMember(_key, member, shared);
    }
    if (!transfer) {
      final expense = _kind == TxnKind.expense;
      final merchant = expense ? _merchant.text : '';
      final method = expense ? _method : null;
      final source = _kind == TxnKind.income ? _source.text : '';
      if (merchant.trim().isNotEmpty ||
          method != null ||
          source.trim().isNotEmpty) {
        await widget.repo.setDetails(_key, merchant, method, source);
      }
    }
  }

  Future<void> _newCategory(List<Row_> cats) async {
    final name = TextEditingController();
    String? parent;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          TextField(
              controller: name,
              autofocus: true,
              decoration: InputDecoration(labelText: c.tr('name'))),
          DropdownButtonFormField<String?>(
            initialValue: null,
            isExpanded: true,
            decoration: InputDecoration(labelText: c.tr('parent')),
            items: [
              DropdownMenuItem(value: null, child: Text(c.tr('noParent'))),
              for (final p in cats.where(
                  (x) => x['kind'] == _kind.name && x['parent_id'] == null))
                DropdownMenuItem(
                    value: p['id'] as String,
                    child: Text(c.category(p['name']))),
            ],
            onChanged: (v) => parent = v,
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(c.tr('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(c.tr('saveProfile'))),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty || !mounted) return;
    try {
      final id = await widget.repo
          .addCategory(_kind.name, name.text.trim(), parent);
      if (mounted) {
        setState(() {
          _category = id;
          _data = _fetch();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'failed');
    }
  }
  late TxnKind _kind = widget.preset ??
      (widget.copyOf?['kind'] == 'income' ? TxnKind.income : TxnKind.expense);

  @override
  void initState() {
    super.initState();
    final r = widget.copyOf;
    if (r == null) return;
    _account = r['account_id'];
    _category = r['category_id'];
    _amount.text = minorToPlain(r['amount'], r['currency']);
    _note.text = r['note'] ?? '';
    _tags.text = ((r['tags'] as List?) ?? const []).join(', ');
    _merchant.text = r['merchant'] ?? '';
    _source.text = r['source'] ?? '';
    _method = r['payment_method'];
    _member = r['member_id'];
    _shared = r['shared'] == true;
  }
  String? _account, _to, _category, _error;
  DateTime _date = DateTime.now();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_amount, _received, _fee, _note, _tags, _merchant, _source]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(Row_ from, Row_? to) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final currency = from['currency'] as String;
      final transfer = _kind == TxnKind.transfer;
      if (transfer && to == null) throw const FormatException();
      final amount = parseMinor(_amount.text, currency);
      if (amount == 0) throw const FormatException();
      if (!transfer &&
          await widget.repo.hasDuplicate(from['id'], _kind, amount, _date)) {
        if (!mounted) return;
        final go = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            content: Text(c.tr('duplicateAsk')),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: Text(c.tr('cancel'))),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(c.tr('saveAnyway'))),
            ],
          ),
        );
        if (go != true) {
          if (mounted) setState(() => _busy = false);
          return;
        }
      }
      if (_parts != null) {
        await widget.repo.postSplit(
          key: _key,
          accountId: from['id'],
          date: _date,
          parts: _parts!,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          tags: parseTags(_tags.text),
        );
        await _applyMember(false);
        if (mounted) Navigator.pop(context, true);
        return;
      }
      await widget.repo.post(
        key: _key,
        kind: _kind,
        accountId: from['id'],
        amount: amount,
        date: _date,
        categoryId: transfer ? null : _category,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        toAccountId: transfer ? to!['id'] : null,
        toAmount: transfer && to!['currency'] != currency
            ? parseMinor(_received.text, to['currency'])
            : null,
        fee: transfer && _fee.text.trim().isNotEmpty
            ? parseMinor(_fee.text, currency)
            : 0,
        tags: parseTags(_tags.text),
      );
      await _applyMember(transfer);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is PostgrestException && e.message == 'key reused'
            ? 'already'
            : 'failed';
      });
    }
  }

  Widget _number(TextEditingController c, String label, {bool focus = false}) =>
      TextField(
        controller: c,
        autofocus: focus,
        readOnly: identical(c, _amount) && _parts != null,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
      );

  Widget _pick(String label, String? value, Iterable<Row_> rows,
          String Function(Row_) name, void Function(String?) set) =>
      DropdownButtonFormField<String>(
        key: ValueKey('$label$_kind$_account'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: context.tr(label)),
        items: [
          for (final r in rows)
            DropdownMenuItem(value: r['id'] as String, child: Text(name(r))),
        ],
        onChanged: (v) => setState(() => set(v)),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) return Text(context.tr('failed'));
            if (!snap.hasData) return const LinearProgressIndicator();
            bool cash(Row_ a) => a['type'] == 'cash';
            final all = snap.data![0];
            final accounts = switch (widget.flow) {
              'withdraw' => all.where((a) => !cash(a)).toList(),
              'deposit' || 'spend' => all.where(cash).toList(),
              _ => all,
            };
            if (accounts.isEmpty) return Text(context.tr('needAccount'));
            final from = accounts.firstWhere((a) => a['id'] == _account,
                orElse: () => accounts.first);
            final others = all.where((a) =>
                a['id'] != from['id'] &&
                switch (widget.flow) {
                  'withdraw' => cash(a),
                  'deposit' => !cash(a),
                  _ => true,
                });
            final to = others.where((a) => a['id'] == _to).firstOrNull;
            final transfer = _kind == TxnKind.transfer;
            String accountName(Row_ a) => '${a['name']} (${a['currency']})';
            return SingleChildScrollView(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    if (widget.flow == null)
                      SegmentedButton<TxnKind>(
                      segments: [
                        for (final k in [
                          TxnKind.expense,
                          TxnKind.income,
                          TxnKind.transfer,
                        ])
                          ButtonSegment(
                              value: k, label: Text(context.tr(k.name))),
                      ],
                      selected: {_kind},
                      onSelectionChanged: (s) => setState(() {
                        _kind = s.first;
                        _category = null;
                        _parts = null;
                      }),
                    ),
                    _number(_amount,
                        '${context.tr('amount')} (${from['currency']})',
                        focus: true),
                    _pick('account', from['id'], accounts, accountName, (v) {
                      _account = v;
                      _to = null;
                      _parts = null; // amounts were in the old currency
                    }),
                    if (transfer) ...[
                      _pick('to', _to, others, accountName, (v) => _to = v),
                      if (to != null && to['currency'] != from['currency'])
                        _number(_received,
                            '${context.tr('received')} (${to['currency']})'),
                      // Paying a credit card: amount = principal, this = interest.
                      _number(
                          _fee,
                          context.tr(to != null &&
                                  (to['type'] == 'credit_card' ||
                                      to['type'] == 'loan')
                              ? 'interest'
                              : 'fee')),
                    ] else if (_parts == null)
                      Row(spacing: 8, children: [
                        Expanded(
                          child: _pick(
                              'category',
                              _category,
                              snap.data![1]
                                  .where((c) => c['kind'] == _kind.name),
                              (c) {
                                final n = context.category(c['name']);
                                final p = snap.data![1]
                                    .where((x) => x['id'] == c['parent_id'])
                                    .firstOrNull;
                                return p == null
                                    ? n
                                    : '${context.category(p['name'])} › $n';
                              },
                              (v) => _category = v),
                        ),
                        IconButton.filledTonal(
                          tooltip: context.tr('newCategory'),
                          icon: const Icon(Icons.add),
                          onPressed: () => _newCategory(snap.data![1]),
                        ),
                      ]),
                    if (_kind == TxnKind.expense && widget.flow == null)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                          TextButton.icon(
                            icon: const Icon(Icons.call_split),
                            label: Text(_parts == null
                                ? context.tr('split')
                                : '${context.tr('split')} · ${_parts!.length}'),
                            onPressed: () =>
                                _split(from['currency'], snap.data![1]),
                          ),
                          if (_parts != null)
                            IconButton(
                              tooltip: context.tr('cancel'),
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() => _parts = null),
                            ),
                        ]),
                      ),
                    TextField(
                        controller: _note,
                        decoration:
                            InputDecoration(labelText: context.tr('note'))),
                    TextField(
                        controller: _tags,
                        decoration:
                            InputDecoration(labelText: context.tr('tags'))),
                    DetailFields(
                      expense: _kind == TxnKind.expense,
                      income: _kind == TxnKind.income,
                      merchant: _merchant,
                      source: _source,
                      method: _method,
                      onMethod: (v) => _method = v,
                    ),
                    if (!transfer && snap.data![2].isNotEmpty)
                      DropdownButtonFormField<String?>(
                        initialValue: _member,
                        isExpanded: true,
                        decoration:
                            InputDecoration(labelText: context.tr('member')),
                        items: [
                          DropdownMenuItem(
                              value: null, child: Text(context.tr('noParent'))),
                          for (final m in snap.data![2])
                            DropdownMenuItem(
                                value: m['id'] as String, child: Text(m['name'])),
                        ],
                        onChanged: (v) => _member = v,
                      ),
                    if (_kind == TxnKind.expense && widget.flow == null)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(context.tr('shared')),
                        value: _shared,
                        onChanged: (v) => setState(() => _shared = v),
                      ),
                    TextButton.icon(
                      icon: const Icon(Icons.calendar_today),
                      label: Text(MaterialLocalizations.of(context)
                          .formatMediumDate(_date)),
                      onPressed: () async {
                        final d = await showDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: DateTime(2000),
                            lastDate: DateTime.now());
                        if (d != null && mounted) setState(() => _date = d);
                      },
                    ),
                    if (_error != null) Text(context.tr(_error!)),
                    FilledButton(
                        onPressed: _busy ? null : () => _save(from, to),
                        child: Text(context.tr('saveEntry'))),
                  ]),
            );
          },
        ),
      );
}
