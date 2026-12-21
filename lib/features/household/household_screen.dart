import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

typedef _Rows = List<Map<String, dynamic>>;

/// Shows the first household you belong to (the screen manages one).
class HouseholdScreen extends StatefulWidget {
  const HouseholdScreen({super.key});
  @override
  State<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends State<HouseholdScreen> {
  final _db = Supabase.instance.client;
  late final _repo = LedgerRepository(_db);
  late Future<(_Rows, _Rows, _Rows)> _data = _load();
  final _name = TextEditingController(), _code = TextEditingController();

  Future<(_Rows, _Rows, _Rows)> _load() async {
    final households = await _repo.households();
    final accounts = await _repo.balances();
    final people = households.isEmpty
        ? <Map<String, dynamic>>[]
        : await _repo.householdPeople(households.first['id']);
    return (households, accounts, people);
  }

  void _reload() => setState(() => _data = _load());

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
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

  Future<void> _invite(String householdId) async {
    try {
      final code = await _repo.createInvite(householdId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(c.tr('inviteCode')),
          content: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
            SelectableText(code,
                style: Theme.of(c).textTheme.headlineSmall,
                textDirection: TextDirection.ltr),
            Text(c.tr('inviteHint')),
          ]),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (c.mounted) Navigator.pop(c);
              },
              child: Text(c.tr('copy')),
            ),
            FilledButton(
                onPressed: () => Navigator.pop(c), child: Text(c.tr('close'))),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.tr('failed'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('household'))),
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
            final (households, accounts, people) = snap.data!;
            if (households.isEmpty) {
              return ListView(padding: const EdgeInsets.all(16), children: [
                TextField(
                    controller: _name,
                    decoration:
                        InputDecoration(labelText: context.tr('householdName'))),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () {
                    final n = _name.text.trim();
                    if (n.isNotEmpty) _run(() => _repo.createHousehold(n));
                  },
                  child: Text(context.tr('createHousehold')),
                ),
                const Divider(height: 40),
                TextField(
                    controller: _code,
                    decoration:
                        InputDecoration(labelText: context.tr('inviteCode'))),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: () {
                    final c = _code.text.trim();
                    if (c.isNotEmpty) _run(() => _repo.joinHousehold(c));
                  },
                  child: Text(context.tr('joinHousehold')),
                ),
              ]);
            }
            final h = households.first;
            final me = _db.auth.currentUser?.id;
            final iAmOwner =
                people.any((p) => p['user_id'] == me && p['role'] == 'owner');
            return ListView(children: [
              ListTile(
                title: Text(h['name'],
                    style: Theme.of(context).textTheme.titleLarge),
              ),
              ListTile(title: Text(context.tr('people'))),
              for (final p in people)
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(p['display_name']),
                  trailing:
                      p['role'] == 'owner' ? Text(context.tr('ownerRole')) : null,
                ),
              if (iAmOwner)
                ListTile(
                  leading: const Icon(Icons.person_add_alt),
                  title: Text(context.tr('invite')),
                  onTap: () => _invite(h['id']),
                ),
              const Divider(),
              ListTile(
                title: Text(context.tr('sharedAccounts')),
                subtitle: Text(context.tr('shareHint')),
              ),
              for (final a in accounts)
                if (a['user_id'] == me)
                  SwitchListTile(
                    title: Text('${a['name']} (${a['currency']})'),
                    value: a['household_id'] == h['id'],
                    onChanged: (on) =>
                        _run(() => _repo.shareAccount(a['id'], on ? h['id'] : null)),
                  ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout),
                title: Text(context.tr('leave')),
                onTap: () => _run(() => _repo.leaveHousehold(h['id'])),
              ),
            ]);
          },
        ),
      );
}
