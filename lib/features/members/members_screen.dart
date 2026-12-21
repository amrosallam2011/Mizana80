import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});
  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final _repo = LedgerRepository(Supabase.instance.client);
  late Future<List<Map<String, dynamic>>> _members = _repo.members();

  void _reload() => setState(() => _members = _repo.members());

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

  Future<void> _add() async {
    final ctl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(labelText: c.tr('name')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(c.tr('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, ctl.text.trim()),
              child: Text(c.tr('saveProfile'))),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) await _run(() => _repo.addMember(name));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('members'))),
        floatingActionButton: FloatingActionButton(
            tooltip: context.tr('addNew'),
            onPressed: _add,
            child: const Icon(Icons.person_add_alt)),
        body: FutureBuilder(
          future: _members,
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
            return ListView(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(context.tr('memberHint'),
                    style: Theme.of(context).textTheme.bodySmall),
              ),
              if (snap.data!.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(child: Text(context.tr('noMembers'))),
                ),
              for (final m in snap.data!)
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(m['name']),
                  trailing: IconButton(
                    tooltip: context.tr('delete'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _run(() => _repo.deleteMember(m['id'])),
                  ),
                ),
            ]);
          },
        ),
      );
}
