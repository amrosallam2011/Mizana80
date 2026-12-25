import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ledger.dart';
import '../../core/outbox.dart';
import '../../core/reminders.dart';
import '../../core/skeleton.dart';
import '../../core/strings.dart';
import '../../main.dart';
import '../accounts/accounts_screen.dart';
import '../transactions/entry_sheet.dart';
import '../cash/cash_screen.dart';
import '../profile/profile_screen.dart';
import '../reports/reports_screen.dart';
import '../transactions/history_screen.dart';

typedef _Rows = List<Map<String, dynamic>>;

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _repo = LedgerRepository(Supabase.instance.client);
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _currency =
      Supabase.instance.client.auth.currentUser?.userMetadata?['currency'];
  bool _hide = false;
  late Future<List<_Rows>> _data = _fetch();

  @override
  void initState() {
    super.initState();
    Outbox.synced.addListener(_reload);
    Outbox.start();
    _loadPrefs();
    _repo.runRecurring().then((n) {
      if (n > 0 && mounted) _reload();
    });
  }

  @override
  void dispose() {
    Outbox.synced.removeListener(_reload);
    Outbox.stop();
    super.dispose();
  }

  Future<List<_Rows>> _fetch() async {
    // Resolve titles before awaiting, while the context is still usable.
    final bill = context.tr('billDue'), income = context.tr('incomeDue');
    final data = await _fetchAll();
    // Rules are index 6 of the fetch; reminders are rebuilt on every refresh.
    Reminders.reschedule(data[6], billTitle: bill, incomeTitle: income)
        .catchError((_) {});
    return data;
  }

  Future<List<_Rows>> _fetchAll() => Future.wait([
        _repo.balances(),
        _repo.periodTotals(_range.start, _range.end, _account, _category, _member),
        _repo.periodCategories(
            _range.start, _range.end, _account, _category, _member),
        _repo.history(),
        _repo.categories(),
        _repo.budgets(),
        _repo.rules(),
        _repo.goals(),
        _repo.members(),
      ]);

  void _reload() => setState(() => _data = _fetch());

  String _period = 'month'; // month, quarter, year or custom
  DateTimeRange? _custom;
  String? _account, _category, _member;
  Set<String> _hidden = {};
  static const _sections = [
    'balances', 'summary', 'spending', 'budgets', 'goals', 'upcoming', 'recent',
  ];

  DateTimeRange get _range {
    final y = _month.year;
    switch (_period) {
      case 'quarter':
        final s = (_month.month - 1) ~/ 3 * 3 + 1;
        return DateTimeRange(start: DateTime(y, s), end: DateTime(y, s + 3, 0));
      case 'year':
        return DateTimeRange(start: DateTime(y), end: DateTime(y, 12, 31));
      case 'custom':
        if (_custom != null) return _custom!;
    }
    return DateTimeRange(
        start: DateTime(y, _month.month), end: DateTime(y, _month.month + 1, 0));
  }

  void _shiftMonth(int by) {
    final step = const {'quarter': 3, 'year': 12}[_period] ?? 1;
    _month = DateTime(_month.year, _month.month + by * step);
    _reload();
  }

  Future<bool> _pickRange() async {
    final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime.now(),
        initialDateRange: _custom);
    if (r != null) _custom = r;
    return r != null;
  }

  String get _prefKey =>
      'dash_hidden:${Supabase.instance.client.auth.currentUser?.id}';

  Future<void> _loadPrefs() async {
    final saved = (await SharedPreferences.getInstance()).getStringList(_prefKey);
    if (saved != null && mounted) setState(() => _hidden = saved.toSet());
  }

  void _customize() => showModalBottomSheet<void>(
        context: context,
        builder: (_) => StatefulBuilder(
          builder: (c, setSheet) => Column(mainAxisSize: MainAxisSize.min, children: [
            for (final id in _sections)
              CheckboxListTile(
                title: Text(c.tr('w_$id')),
                value: !_hidden.contains(id),
                onChanged: (on) async {
                  setSheet(() {});
                  setState(() => on! ? _hidden.remove(id) : _hidden.add(id));
                  (await SharedPreferences.getInstance())
                      .setStringList(_prefKey, _hidden.toList());
                },
              ),
          ]),
        ),
      );

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) _reload();
  }

  int _sum(Iterable<Map<String, dynamic>> rows, String key) =>
      rows.fold(0, (s, r) => s + (r[key] as int));

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = _period == 'custom' || !_range.end.isBefore(now);
    return Scaffold(
      appBar: AppBar(
        title: Text(appName),
        actions: [
          IconButton(
            tooltip: context.tr('reports'),
            icon: const Icon(Icons.bar_chart),
            onPressed: () => _open(const ReportsScreen()),
          ),
          IconButton(
            tooltip: context.tr('dashboard'),
            icon: Icon(_hide ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _hide = !_hide),
          ),
          IconButton(
            tooltip: context.tr('history'),
            icon: const Icon(Icons.receipt_long),
            onPressed: () => _open(HistoryScreen(_repo)),
          ),
          IconButton(
            tooltip: context.tr('accounts'),
            icon: const Icon(Icons.account_balance_wallet_outlined),
            onPressed: () => _open(const AccountsScreen()),
          ),
          IconButton(
            tooltip: context.tr('profile'),
            icon: const Icon(Icons.person_outline),
            onPressed: () => _open(const ProfileScreen()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(context.tr('quick')),
        onPressed: () async {
          final saved = await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            builder: (_) => EntrySheet(_repo),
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
          if (!snap.hasData) return const DashboardSkeleton();
          final [
            accounts, months, cats, recent, allCategories, budgets, rules, goals,
            members,
          ] = snap.data!;
          bool show(String id) => !_hidden.contains(id);
          final currencies = {
            for (final r in [...accounts, ...months]) r['currency'] as String,
          }.toList()
            ..sort();
          if (currencies.isEmpty) {
            return Center(child: Text(context.tr('needAccount')));
          }
          final cur =
              currencies.contains(_currency) ? _currency! : currencies.first;
          bool mine(Map<String, dynamic> r) => r['currency'] == cur;
          final own = accounts.where(mine);
          final assets = _sum(own.where((a) => a['balance'] > 0), 'balance');
          final debts = -_sum(own.where((a) => a['balance'] < 0), 'balance');
          final cash = _sum(own.where((a) => a['type'] == 'cash'), 'balance');
          final totals = months.where(mine).firstOrNull;
          final income = (totals?['income'] ?? 0) as int;
          final spent = (totals?['expense'] ?? 0) as int;
          final saved = income - spent;
          final categories = cats.where(mine).toList()
            ..removeWhere((c) => (c['total'] as int) <= 0)
            ..sort((a, b) => (b['total'] as int).compareTo(a['total'] as int));
          final top = categories.isEmpty ? 1 : categories.first['total'] as int;

          String money(int v) => _hide ? '••••' : formatMinor(v, cur);
          Widget text(String s, [TextStyle? style]) =>
              Text(s, textDirection: TextDirection.ltr, style: style);
          Widget tile(String label, int value,
                  [Color? color, VoidCallback? onTap]) =>
              Expanded(
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.tr(label),
                              style: Theme.of(context).textTheme.labelMedium),
                          const SizedBox(height: 4),
                          text(money(value),
                              TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16)),
                        ]),
                  ),
                  ),
                ),
              );

          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
            children: [
              const SyncBanner(),
              if (currencies.length > 1)
                Wrap(spacing: 8, children: [
                  for (final c in currencies)
                    ChoiceChip(
                      label: Text(c),
                      selected: c == cur,
                      onSelected: (_) => setState(() => _currency = c),
                    ),
                ]),
              if (show('balances')) ...[
              Card(
                color: navy,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    Text(context.tr('netWorth'),
                        style: const TextStyle(color: Colors.white70)),
                    text(money(assets - debts),
                        const TextStyle(
                            color: gold,
                            fontSize: 32,
                            fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
              Row(children: [tile('assets', assets), tile('liabilities', debts)]),
              Row(children: [
                tile('cashAvail', cash),
                IconButton.filledTonal(
                  tooltip: context.tr('cashTitle'),
                  icon: const Icon(Icons.payments_outlined),
                  onPressed: () => _open(CashScreen(_repo)),
                ),
              ]),
              ],
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final p in ['month', 'quarter', 'year', 'custom'])
                    ButtonSegment(value: p, label: Text(context.tr('${p}P'))),
                ],
                selected: {_period},
                onSelectionChanged: (s) async {
                  if (s.first == 'custom' && !await _pickRange()) return;
                  _period = s.first;
                  _reload();
                },
              ),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed:
                        _period == 'custom' ? null : () => _shiftMonth(-1)),
                TextButton(
                  onPressed: _period != 'custom'
                      ? null
                      : () async {
                          if (await _pickRange()) _reload();
                        },
                  child: Text(() {
                    final l = MaterialLocalizations.of(context);
                    final r = _range;
                    return switch (_period) {
                      'quarter' =>
                          '${context.tr('quarterP')} ${(r.start.month - 1) ~/ 3 + 1} · ${r.start.year}',
                      'year' => '${r.start.year}',
                      'custom' =>
                        '${l.formatShortDate(r.start)} – ${l.formatShortDate(r.end)}',
                      _ => l.formatMonthYear(_month),
                    };
                  }()),
                ),
                IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: isCurrent ? null : () => _shiftMonth(1)),
              ]),
              ExpansionTile(
                title: Text(context.tr('filters')),
                children: [
                  DropdownButtonFormField<String?>(
                    initialValue: _account,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: context.tr('account')),
                    items: [
                      DropdownMenuItem(
                          value: null, child: Text(context.tr('all'))),
                      for (final a in accounts)
                        DropdownMenuItem(
                            value: a['id'] as String, child: Text(a['name'])),
                    ],
                    onChanged: (v) {
                      _account = v;
                      _reload();
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String?>(
                    initialValue: _category,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: context.tr('category')),
                    items: [
                      DropdownMenuItem(
                          value: null, child: Text(context.tr('all'))),
                      for (final c in allCategories)
                        DropdownMenuItem(
                            value: c['id'] as String,
                            child: Text(context.category(c['name']))),
                    ],
                    onChanged: (v) {
                      _category = v;
                      _reload();
                    },
                  ),
                  if (members.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      initialValue: _member,
                      isExpanded: true,
                      decoration:
                          InputDecoration(labelText: context.tr('member')),
                      items: [
                        DropdownMenuItem(
                            value: null, child: Text(context.tr('all'))),
                        for (final m in members)
                          DropdownMenuItem(
                              value: m['id'] as String, child: Text(m['name'])),
                      ],
                      onChanged: (v) {
                        _member = v;
                        _reload();
                      },
                    ),
                  ],
                  TextButton.icon(
                    icon: const Icon(Icons.tune),
                    label: Text(context.tr('customize')),
                    onPressed: _customize,
                  ),
                ],
              ),
              if (show('summary')) ...[
              Row(children: [
                tile('income', income, Colors.green.shade700,
                    () => _open(HistoryScreen(_repo, kind: 'income', range: _range))),
                tile('expenses', spent, Theme.of(context).colorScheme.error,
                    () => _open(HistoryScreen(_repo, kind: 'expense', range: _range))),
              ]),
              Row(children: [
                tile('saved', saved),
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr('rate'),
                                style:
                                    Theme.of(context).textTheme.labelMedium),
                            const SizedBox(height: 4),
                            text(
                                _hide || income <= 0
                                    ? '—'
                                    : '${saved * 100 ~/ income}%',
                                const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 16)),
                          ]),
                    ),
                  ),
                ),
              ]),
              ],
              if (show('spending') && categories.isNotEmpty && !_hide) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                  child: Text(context.tr('spending'),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                for (final c in categories)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                Text(c['category'] == null
                                    ? context.tr('none')
                                    : context.category(c['category'])),
                                text(
                                    '${money(c['total'])}  ·  ${(c['total'] as int) * 100 ~/ spent}%'),
                              ]),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                              semanticsLabel: c['category'] == null
                                  ? context.tr('none')
                                  : context.category(c['category']),
                              semanticsValue:
                                  '${(c['total'] as int) * 100 ~/ spent}%',
                              value: (c['total'] as int) / top,
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(4),
                              color: emerald),
                        ]),
                  ),
              ],
              if (show('budgets') &&
                  _period == 'month' &&
                  !_hide &&
                  budgets.any(mine))
                ...(() {
                  final names = {
                    for (final c in allCategories) c['id']: c['name'] as String,
                  };
                  return <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                      child: Text(context.tr('w_budgets'),
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    for (final b in budgets.where(mine))
                      Builder(builder: (context) {
                        final name = names[b['category_id']] ?? '';
                        final limit = b['monthly_limit'] as int;
                        final spent = categories
                            .where((c) => c['category'] == name)
                            .fold(0, (s, c) => s + (c['total'] as int));
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(context.category(name)),
                                      text('${money(spent)} / ${money(limit)}'),
                                    ]),
                                const SizedBox(height: 4),
                                LinearProgressIndicator(
                                  semanticsLabel: context.category(name),
                                  semanticsValue: '${spent * 100 ~/ limit}%',
                                  value: (spent / limit).clamp(0.0, 1.0).toDouble(),
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(4),
                                  color: spent > limit
                                      ? Theme.of(context).colorScheme.error
                                      : emerald,
                                ),
                              ]),
                        );
                      }),
                  ];
                })(),
              if (show('goals') && !_hide)
                ...(() {
                  final byId = {for (final a in accounts) a['id']: a};
                  final mineGoals = [
                    for (final g in goals)
                      if (byId[g['account_id']]?['currency'] == cur) g,
                  ];
                  if (mineGoals.isEmpty) return <Widget>[];
                  return <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                      child: Text(context.tr('w_goals'),
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    for (final g in mineGoals)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(g['name']),
                                    text('${money(byId[g['account_id']]!['balance'])} / ${money(g['target'])}'),
                                  ]),
                              const SizedBox(height: 4),
                              LinearProgressIndicator(
                                semanticsLabel: g['name'],
                                semanticsValue:
                                    '${(byId[g['account_id']]!['balance'] as int) * 100 ~/ (g['target'] as int)}%',
                                value: ((byId[g['account_id']]!['balance'] as int) /
                                        (g['target'] as int))
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                                minHeight: 8,
                                borderRadius: BorderRadius.circular(4),
                                color: emerald,
                              ),
                            ]),
                      ),
                  ];
                })(),
              if (show('upcoming'))
                ...(() {
                  final currencyOf = {
                    for (final a in accounts) a['id']: a['currency'],
                  };
                  final due = [
                    for (final r in rules)
                      if (r['active'] == true &&
                          r['kind'] == 'expense' &&
                          currencyOf[r['account_id']] == cur)
                        (nextDue(r), r),
                  ]..sort((a, b) => a.$1.compareTo(b.$1));
                  if (due.isEmpty) return <Widget>[];
                  return <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                      child: Text(context.tr('w_upcoming'),
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    for (final (date, r) in due.take(5))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(r['note'] ?? context.tr('expense')),
                        subtitle: Text(
                            MaterialLocalizations.of(context).formatMediumDate(date)),
                        trailing: text(money(r['amount'])),
                      ),
                  ];
                })(),
              if (show('recent')) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                child: Text(context.tr('recent'),
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final r in recent.where(mine).take(5))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(r['category'] != null
                      ? context.category(r['category'])
                      : context.tr(r['kind'])),
                  subtitle: Text('${r['account']} · ${r['occurred_on']}'),
                  trailing: text(money(r['amount'])),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
