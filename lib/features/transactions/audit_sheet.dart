import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

const _labels = {
  'occurred_on': 'date',
  'note': 'note',
  'tags': 'tagsShort',
  'category_id': 'category',
  'merchant': 'merchant',
  'payment_method': 'method',
  'source': 'source',
  'member': 'member',
  'shared': 'shared',
};

class AuditSheet extends StatefulWidget {
  const AuditSheet(this.repo, this.txnId, {super.key});
  final LedgerRepository repo;
  final String txnId;
  @override
  State<AuditSheet> createState() => _AuditSheetState();
}

class _AuditSheetState extends State<AuditSheet> {
  late final _data =
      Future.wait([widget.repo.audit(widget.txnId), widget.repo.categories()]);

  String _show(String field, dynamic v, Map<String, String> categories) {
    if (v == null || (v is List && v.isEmpty)) return '—';
    return switch (field) {
      'category_id' => context.category(categories[v] ?? '?'),
      'tags' => (v as List).map((t) => '#$t').join(' '),
      _ => '$v',
    };
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text(context.tr('failed')));
            if (!snap.hasData) return const LinearProgressIndicator();
            final rows = snap.data![0];
            final categories = {
              for (final c in snap.data![1]) c['id'] as String: c['name'] as String,
            };
            if (rows.isEmpty) return Center(child: Text(context.tr('noAudit')));
            final l10n = MaterialLocalizations.of(context);
            return ListView(children: [
              for (final r in rows)
                ListTile(
                  title: Builder(builder: (_) {
                    final at = DateTime.parse(r['changed_at']).toLocal();
                    return Text(
                        '${l10n.formatMediumDate(at)} ${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(at))}');
                  }),
                  subtitle: Text([
                    for (final f in (r['new_values'] as Map).keys)
                      if (jsonEncode(r['old_values'][f]) !=
                          jsonEncode(r['new_values'][f]))
                        '${context.tr(_labels[f] ?? 'edit')}: '
                            '${_show(f, r['old_values'][f], categories)} → '
                            '${_show(f, r['new_values'][f], categories)}',
                  ].join('\n')),
                ),
            ]);
          },
        ),
      );
}
