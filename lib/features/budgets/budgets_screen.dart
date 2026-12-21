import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

typedef _Rows = List<Map<String, dynamic>>;

class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({super.key});
  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> {
  final _repo = LedgerRepository(Supabase.instance.client);
  late Future<List<_Rows>> _data = _load();
  String? _currency;

  Future<List<_Rows>> _load() =>
      Future.wait([_repo.budgets(), _repo.categories(), _repo.balances()]);

  void _reload() => setState(() => _data = _load());

  Future<void> _edit(Map<String, dynamic> category, String cur, int? current) async {
    final ctl = TextEditingController(
        text: current == null ? '' : minorToPlain(current, cur));
    // 0 means "remove the limit"; null means cancelled.
    final result = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.category(category['name'])),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: '${c.tr('limit')} ($cur)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(c.tr('cancel'))),
          if (current != null)
            TextButton(onPressed: () => Navigator.pop(c, 0), child: Text(c.tr('clear'))),
          FilledButton(
            onPressed: () {
              try {
                final v = parseMinor(ctl.text, cur);
                if (v > 0) Navigator.pop(c, v);
              } catch (_) {}
            },
            child: Text(c.tr('saveProfile')),
          ),
        ],
      ),
    );
    if (result == null) return;
    try {
      await _repo.setBudget(category['id'], cur, result == 0 ? null : result);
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
        appBar: AppBar(title: Text(context.tr('budgets'))),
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
            final [budgets, categories, accounts] = snap.data!;
            final currencies = {for (final a in accounts) a['currency'] as String}.toList()..sort();
            if (currencies.isEmpty) return Center(child: Text(context.tr('needAccount')));
            final cur = currencies.contains(_currency) ? _currency! : currencies.first;
            final limits = {
              for (final b in budgets)
                if (b['currency'] == cur) b['category_id']: b['monthly_limit'] as int,
            };
            return ListView(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: DropdownButtonFormField<String>(
                  initialValue: cur,
                  decoration: InputDecoration(labelText: context.tr('currency')),
                  items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))],
                  onChanged: (v) => setState(() => _currency = v),
                ),
              ),
              for (final c in categories)
                if (c['kind'] == 'expense')
                  ListTile(
                    title: Text(context.category(c['name'])),
                    trailing: Text(
                        limits[c['id']] == null ? '—' : formatMinor(limits[c['id']]!, cur),
                        textDirection: TextDirection.ltr),
                    onTap: () => _edit(c, cur, limits[c['id']]),
                  ),
            ]);
          },
        ),
      );
}
