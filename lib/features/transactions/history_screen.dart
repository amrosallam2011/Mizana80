import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';
import 'audit_sheet.dart';
import 'edit_sheet.dart';
import 'entry_sheet.dart';
import 'receipts_sheet.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen(this.repo,
      {super.key, this.kind, this.range, this.accountIds});
  final LedgerRepository repo;
  final String? kind; // opening filters, used when drilling in from a figure
  final DateTimeRange? range;
  final List<String>? accountIds;
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _rows = <Map<String, dynamic>>[];
  String? _kind;
  String _search = '';
  String? _account;
  DateTimeRange? _range;
  String? _currency, _member;
  int? _min, _max;
  var _members = <Map<String, dynamic>>[];
  var _accounts = <Map<String, dynamic>>[];
  bool _busy = false, _more = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _kind = widget.kind;
    _range = widget.range;
    _load();
    () async {
      try {
        final a = await widget.repo.balances();
        final m = await widget.repo.members();
        if (mounted) {
          setState(() {
            _accounts = a;
            _members = m;
          });
        }
      } catch (_) {}
    }();
  }

  Future<void> _load({bool reset = false}) async {
    setState(() {
      _busy = true;
      _failed = false;
      if (reset) _rows.clear();
    });
    try {
      final page = await widget.repo.history(
        kind: _kind,
        search: _search,
        accountId: _account,
        accountIds: widget.accountIds,
        memberId: _member,
        from: _range?.start,
        to: _range?.end,
        currency: _currency,
        minSize: _min,
        maxSize: _max,
        offset: _rows.length,
      );
      _rows.addAll(page);
      _more = page.length == 50;
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _refund(Map<String, dynamic> r) async {
    final cur = r['currency'] as String;
    final ctl =
        TextEditingController(text: minorToPlain(r['amount'] as int, cur));
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.tr('refund')),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: '${c.tr('amount')} ($cur)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(c.tr('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, ctl.text),
              child: Text(c.tr('refund'))),
        ],
      ),
    );
    if (text == null) return;
    try {
      await widget.repo.post(
        key: const Uuid().v4(),
        kind: TxnKind.refund,
        accountId: r['account_id'],
        amount: parseMinor(text, cur),
        date: DateTime.now(),
        refundOf: r['id'],
      );
      if (mounted) await _load(reset: true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('failed'))));
    }
  }

  void _setSize(String text, {required bool min}) {
    if (_busy) return;
    int? v;
    try {
      v = text.trim().isEmpty ? null : parseMinor(text, _currency ?? 'USD');
    } catch (_) {
      return; // ignore input that isn't a valid amount
    }
    if (min) {
      _min = v;
    } else {
      _max = v;
    }
    _load(reset: true);
  }

  Future<void> _duplicate(Map<String, dynamic> r) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => EntrySheet(widget.repo, copyOf: r),
    );
    if (saved == true && mounted) _load(reset: true);
  }

  void _receipts(Map<String, dynamic> r) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ReceiptsSheet(widget.repo, r['id']),
      );

  void _audit(Map<String, dynamic> r) => showModalBottomSheet<void>(
        context: context,
        builder: (_) => AuditSheet(widget.repo, r['id']),
      );

  Future<void> _edit(Map<String, dynamic> r) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => EditSheet(widget.repo, r),
    );
    if (saved == true && mounted) _load(reset: true);
  }

  Future<void> _reverse(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(c.tr('reverseAsk')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(c.tr('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(c.tr('reverse'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.repo.reverse(const Uuid().v4(), id);
      if (mounted) await _load(reset: true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('failed'))));
    }
  }

  Widget _tile(Map<String, dynamic> r) {
    final kind = r['kind'] as String;
    final reversed = r['reversed'] as bool;
    final color = switch (kind) {
      'income' || 'refund' => Colors.green.shade700,
      'expense' => Theme.of(context).colorScheme.error,
      _ => null,
    };
    return ListTile(
      title: Text(r['category'] != null
          ? context.category(r['category'])
          : context.tr(kind)),
      subtitle: Text([
        r['account'],
        r['occurred_on'],
        if (r['note'] != null) r['note'],
        if (r['merchant'] != null) r['merchant'],
        if (r['source'] != null) '${context.tr('source')}: ${r['source']}',
        if (r['payment_method'] != null) context.tr('pm_${r['payment_method']}'),
        if (r['member'] != null) '${context.tr('member')}: ${r['member']}',
        if (r['shared'] == true) context.tr('shared'),
        if ((r['tags'] as List?)?.isNotEmpty ?? false)
          (r['tags'] as List).map((t) => '#$t').join(' '),
        if (reversed) context.tr('reversed'),
      ].join('\n')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(formatMinor(r['amount'], r['currency']),
            textDirection: TextDirection.ltr,
            style: TextStyle(
                color: color,
                decoration: reversed ? TextDecoration.lineThrough : null)),
        if (!reversed && kind != 'reversal')
          PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: (v) => switch (v) {
              'refund' => _refund(r),
              'edit' => _edit(r),
              'audit' => _audit(r),
              'receipts' => _receipts(r),
              'duplicate' => _duplicate(r),
              _ => _reverse(r['id']),
            },
            itemBuilder: (_) => [
              if (kind == 'income' || kind == 'expense' || kind == 'transfer')
                PopupMenuItem(value: 'edit', child: Text(context.tr('edit'))),
              if (kind == 'income' || kind == 'expense')
                PopupMenuItem(
                    value: 'duplicate', child: Text(context.tr('duplicate'))),
              PopupMenuItem(value: 'receipts', child: Text(context.tr('receipts'))),
              PopupMenuItem(value: 'audit', child: Text(context.tr('audit'))),
              if (kind == 'expense')
                PopupMenuItem(value: 'refund', child: Text(context.tr('refund'))),
              PopupMenuItem(value: 'reverse', child: Text(context.tr('reverse'))),
            ],
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('history'))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: context.tr('search')),
              onSubmitted: (v) {
                if (_busy) return;
                _search = v;
                _load(reset: true);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(spacing: 8, children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  key: ValueKey(_accounts.length),
                  initialValue: _account,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('account')),
                  items: [
                    DropdownMenuItem(
                        value: null, child: Text(context.tr('all'))),
                    for (final a in _accounts)
                      DropdownMenuItem(
                          value: a['id'] as String, child: Text(a['name'])),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) {
                          _account = v;
                          _load(reset: true);
                        },
                ),
              ),
              ActionChip(
                avatar: const Icon(Icons.date_range, size: 18),
                label: Text(_range == null
                    ? context.tr('dates')
                    : '${MaterialLocalizations.of(context).formatShortDate(_range!.start)} – ${MaterialLocalizations.of(context).formatShortDate(_range!.end)}'),
                onPressed: _busy
                    ? null
                    : () async {
                        final r = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(2000),
                            lastDate: DateTime.now(),
                            initialDateRange: _range);
                        if (r != null && mounted) {
                          _range = r;
                          _load(reset: true);
                        }
                      },
              ),
              if (_range != null)
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _busy
                      ? null
                      : () {
                          _range = null;
                          _load(reset: true);
                        },
                ),
            ]),
          ),
          ExpansionTile(
            title: Text(context.tr('moreFilters')),
            children: [
              if (_members.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: DropdownButtonFormField<String?>(
                    initialValue: _member,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: context.tr('member')),
                    items: [
                      DropdownMenuItem(
                          value: null, child: Text(context.tr('all'))),
                      for (final m in _members)
                        DropdownMenuItem(
                            value: m['id'] as String, child: Text(m['name'])),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) {
                            _member = v;
                            _load(reset: true);
                          },
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(spacing: 8, children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      key: ValueKey(_accounts.length),
                      initialValue: _currency,
                      isExpanded: true,
                      decoration:
                          InputDecoration(labelText: context.tr('currency')),
                      items: [
                        DropdownMenuItem(
                            value: null, child: Text(context.tr('all'))),
                        for (final c in {
                          for (final a in _accounts) a['currency'] as String
                        })
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: _busy
                          ? null
                          : (v) {
                              _currency = v;
                              _load(reset: true);
                            },
                    ),
                  ),
                  for (final (label, isMin) in [
                    ('minAmount', true),
                    ('maxAmount', false),
                  ])
                    Expanded(
                      child: TextField(
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            InputDecoration(labelText: context.tr(label)),
                        onSubmitted: (v) => _setSize(v, min: isMin),
                      ),
                    ),
                ]),
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(spacing: 8, children: [
              for (final k in [null, 'expense', 'income', 'transfer'])
                ChoiceChip(
                  label: Text(context.tr(k ?? 'all')),
                  selected: _kind == k,
                  onSelected: _busy
                      ? null
                      : (_) {
                          _kind = k;
                          _load(reset: true);
                        },
                ),
            ]),
          ),
          Expanded(
            child: ListView(children: [
              for (final r in _rows) _tile(r),
              if (_busy)
                const Center(child: CircularProgressIndicator())
              else if (_failed)
                TextButton(
                    onPressed: _load, child: Text(context.tr('failed')))
              else if (_rows.isEmpty)
                Center(child: Text(context.tr('noEntries')))
              else if (_more)
                TextButton(onPressed: _load, child: Text(context.tr('more'))),
            ]),
          ),
        ]),
      );
}
