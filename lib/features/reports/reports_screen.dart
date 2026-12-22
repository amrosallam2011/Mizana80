import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

typedef _Rows = List<Map<String, dynamic>>;

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _repo = LedgerRepository(Supabase.instance.client);
  String? _account, _currency;
  late Future<List<_Rows>> _data = _load();

  Future<List<_Rows>> _load() {
    final now = DateTime.now();
    return Future.wait([
      _repo.monthlySeries(24, _account),
      _repo.periodCategories(DateTime(now.year, now.month),
          DateTime(now.year, now.month + 1, 0), _account, null),
      _repo.periodCategories(DateTime(now.year, now.month - 1),
          DateTime(now.year, now.month, 0), _account, null),
      _repo.balances(),
    ]);
  }

  void _reload() => setState(() => _data = _load());

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('reports'))),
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
            final [series, cats, prevCats, accounts] = snap.data!;
            final currencies = {
              for (final r in [...series, ...accounts]) r['currency'] as String,
            }.toList()
              ..sort();
            if (currencies.isEmpty) {
              return Center(child: Text(context.tr('needAccount')));
            }
            final cur =
                currencies.contains(_currency) ? _currency! : currencies.first;
            return _body(context, cur, currencies, series, cats, prevCats, accounts);
          },
        ),
      );

  Widget _body(BuildContext context, String cur, List<String> currencies,
      _Rows series, _Rows cats, _Rows prevCats, _Rows accounts) {
    final l10n = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final good = Colors.green.shade700, bad = Theme.of(context).colorScheme.error;

    // (income, expense) per month, in the selected currency.
    final byMonth = <DateTime, (int, int)>{
      for (final r in series)
        if (r['currency'] == cur)
          DateTime.parse(r['month']): (r['income'] as int, r['expense'] as int),
    };
    (int, int) at(DateTime m) => byMonth[DateTime(m.year, m.month)] ?? (0, 0);
    (int, int) span(DateTime from, int months) {
      var income = 0, expense = 0;
      for (var k = 0; k < months; k++) {
        final v = at(DateTime(from.year, from.month + k));
        income += v.$1;
        expense += v.$2;
      }
      return (income, expense);
    }

    final months = [for (var i = 11; i >= 0; i--) DateTime(now.year, now.month - i)];
    var maxValue = 1;
    for (final m in months) {
      final v = at(m);
      if (v.$1 > maxValue) maxValue = v.$1;
      if (v.$2 > maxValue) maxValue = v.$2;
    }
    Widget bar(int v, Color c) => Container(
          width: 6,
          height: v == 0 ? 0 : (120 * v / maxValue).clamp(2.0, 120.0).toDouble(),
          margin: const EdgeInsets.symmetric(horizontal: 1),
          color: c,
        );

    Widget row(String label, int current, int before, bool upIsGood) {
      final d = before == 0 ? null : (current - before) * 100 ~/ before;
      final isGood = d == null ? null : (upIsGood ? d >= 0 : d <= 0);
      return ListTile(
        dense: true,
        title: Text(label),
        subtitle: Text('${formatMinor(current, cur)} / ${formatMinor(before, cur)}',
            textDirection: TextDirection.ltr),
        trailing: Text(
          d == null ? '—' : '${d > 0 ? '+' : ''}$d%',
          textDirection: TextDirection.ltr,
          style: TextStyle(color: isGood == null ? null : (isGood ? good : bad)),
        ),
      );
    }

    Widget compare(String title, (int, int) now_, (int, int) before) => Column(children: [
          ListTile(
              title: Text(title,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          row(context.tr('income'), now_.$1, before.$1, true),
          row(context.tr('expenses'), now_.$2, before.$2, false),
          row(context.tr('saved'), now_.$1 - now_.$2, before.$1 - before.$2, true),
        ]);

    final nowMap = <String, int>{
      for (final r in cats)
        if (r['currency'] == cur) (r['category'] as String?) ?? '': r['total'] as int,
    };
    final prevMap = <String, int>{
      for (final r in prevCats)
        if (r['currency'] == cur) (r['category'] as String?) ?? '': r['total'] as int,
    };
    final names = {...nowMap.keys, ...prevMap.keys}.toList()
      ..sort((a, b) => (nowMap[b] ?? 0).compareTo(nowMap[a] ?? 0));

    return ListView(padding: const EdgeInsets.all(16), children: [
      if (currencies.length > 1)
        Wrap(spacing: 8, children: [
          for (final c in currencies)
            ChoiceChip(
              label: Text(c),
              selected: c == cur,
              onSelected: (_) => setState(() => _currency = c),
            ),
        ]),
      DropdownButtonFormField<String?>(
        initialValue: _account,
        isExpanded: true,
        decoration: InputDecoration(labelText: context.tr('account')),
        items: [
          DropdownMenuItem(value: null, child: Text(context.tr('all'))),
          for (final a in accounts)
            DropdownMenuItem(value: a['id'] as String, child: Text(a['name'])),
        ],
        onChanged: (v) {
          _account = v;
          _reload();
        },
      ),
      const SizedBox(height: 16),
      Text(context.tr('trend'), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      SizedBox(
        height: 150,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final m in months)
            Expanded(
              child: Semantics(
                label: '${l10n.formatMonthYear(m)}: ${context.tr('income')} '
                    '${formatMinor(at(m).$1, cur)}, ${context.tr('expenses')} '
                    '${formatMinor(at(m).$2, cur)}',
                excludeSemantics: true,
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [bar(at(m).$1, good), bar(at(m).$2, bad)]),
                  Text('${m.month}', style: Theme.of(context).textTheme.labelSmall),
                ]),
              ),
            ),
        ]),
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          icon: const Icon(Icons.copy),
          label: Text(context.tr('copyCsv')),
          onPressed: () async {
            final lines = ['month,income,expense,saved'];
            for (final m in months) {
              final v = at(m);
              String signed(int x) => '${x < 0 ? '-' : ''}${minorToPlain(x, cur)}';
              lines.add('${m.year}-${m.month.toString().padLeft(2, '0')},'
                  '${signed(v.$1)},${signed(v.$2)},${signed(v.$1 - v.$2)}');
            }
            await Clipboard.setData(ClipboardData(text: lines.join('\n')));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.tr('copied'))));
            }
          },
        ),
      ),
      const Divider(height: 32),
      compare(context.tr('cmpMonth'), at(DateTime(now.year, now.month)),
          at(DateTime(now.year, now.month - 1))),
      const Divider(height: 32),
      compare(context.tr('cmpYear'), span(DateTime(now.year, 1), now.month),
          span(DateTime(now.year - 1, 1), now.month)),
      const Divider(height: 32),
      ListTile(
          title: Text(context.tr('cmpCategories'),
              style: const TextStyle(fontWeight: FontWeight.w700))),
      for (final n in names)
        row(n.isEmpty ? context.tr('none') : context.category(n), nowMap[n] ?? 0,
            prevMap[n] ?? 0, false),
    ]);
  }
}
