import 'package:flutter/material.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';
import 'detail_fields.dart';

class EditSheet extends StatefulWidget {
  const EditSheet(this.repo, this.row, {super.key});
  final LedgerRepository repo;
  final Map<String, dynamic> row;
  @override
  State<EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<EditSheet> {
  late final _note = TextEditingController(text: widget.row['note']);
  late final _tags = TextEditingController(
      text: ((widget.row['tags'] as List?) ?? const []).join(', '));
  late final _categories = widget.repo.categories();
  late final _members = widget.repo.members();
  late final _merchant = TextEditingController(text: widget.row['merchant']);
  late final _source = TextEditingController(text: widget.row['source']);
  late String? _method = widget.row['payment_method'];
  late String? _member = widget.row['member_id'];
  late bool _shared = widget.row['shared'] == true;
  late DateTime _date = DateTime.parse(widget.row['occurred_on']);
  late String? _category = widget.row['category_id'];
  bool _busy = false, _failed = false;

  @override
  void dispose() {
    _note.dispose();
    _tags.dispose();
    _merchant.dispose();
    _source.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final note = _note.text.trim();
      await widget.repo.editTransaction(
          widget.row['id'], _category, note.isEmpty ? null : note, _date);
      await widget.repo.setTags(widget.row['id'], parseTags(_tags.text));
      final kind = widget.row['kind'];
      if (kind != 'transfer') {
        await widget.repo
            .setMember(widget.row['id'], _member, kind == 'expense' && _shared);
        await widget.repo.setDetails(
          widget.row['id'],
          kind == 'expense' ? _merchant.text : '',
          kind == 'expense' ? _method : null,
          kind == 'income' ? _source.text : '',
        );
      }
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
  Widget build(BuildContext context) {
    final kind = widget.row['kind'] as String;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          if (kind == 'income' || kind == 'expense')
            FutureBuilder(
              future: _categories,
              builder: (context, snap) => DropdownButtonFormField<String>(
                key: ValueKey(snap.hasData),
                initialValue: _category,
                isExpanded: true,
                decoration: InputDecoration(labelText: context.tr('category')),
                items: [
                  for (final c in snap.data ?? const <Map<String, dynamic>>[])
                    if (c['kind'] == kind)
                      DropdownMenuItem(
                          value: c['id'] as String,
                          child: Text(context.category(c['name']))),
                ],
                onChanged: (v) => _category = v,
              ),
            ),
          TextField(
              controller: _note,
              decoration: InputDecoration(labelText: context.tr('note'))),
          TextField(
              controller: _tags,
              decoration: InputDecoration(labelText: context.tr('tags'))),
          DetailFields(
            expense: kind == 'expense',
            income: kind == 'income',
            merchant: _merchant,
            source: _source,
            method: _method,
            onMethod: (v) => _method = v,
          ),
          if (kind != 'transfer')
            FutureBuilder(
              future: _members,
              builder: (context, snap) {
                final members = snap.data ?? const <Map<String, dynamic>>[];
                if (members.isEmpty) return const SizedBox.shrink();
                return DropdownButtonFormField<String?>(
                  initialValue: _member,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('member')),
                  items: [
                    DropdownMenuItem(
                        value: null, child: Text(context.tr('noParent'))),
                    for (final m in members)
                      DropdownMenuItem(
                          value: m['id'] as String, child: Text(m['name'])),
                  ],
                  onChanged: (v) => _member = v,
                );
              },
            ),
          if (kind == 'expense')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('shared')),
              value: _shared,
              onChanged: (v) => setState(() => _shared = v),
            ),
          TextButton.icon(
            icon: const Icon(Icons.calendar_today),
            label: Text(MaterialLocalizations.of(context).formatMediumDate(_date)),
            onPressed: () async {
              final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now());
              if (d != null && mounted) setState(() => _date = d);
            },
          ),
          Text(context.tr('editHint'),
              style: Theme.of(context).textTheme.bodySmall),
          if (_failed) Text(context.tr('failed')),
          FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(context.tr('saveProfile'))),
        ]),
      ),
    );
  }
}
