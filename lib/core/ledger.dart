import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'outbox.dart';

export 'pure.dart';

enum TxnKind { income, expense, transfer, refund, adjustment }

class LedgerRepository {
  LedgerRepository(this._db);
  final SupabaseClient _db;

  /// Sends a write now, or queues it when offline or when older writes wait.
  Future<void> _send(String rpc, Map<String, dynamic> params) async {
    if (await Outbox.length == 0) {
      try {
        await _db.rpc(rpc, params: params).timeout(const Duration(seconds: 8));
        return;
      } catch (e) {
        if (!isNetworkError(e)) rethrow;
      }
    }
    await Outbox.enqueue(rpc, params);
  }

  /// Fetches fresh rows and saves a copy; offline, serves the last copy.
  Future<List<Map<String, dynamic>>> _cached(String key,
      Future<List<Map<String, dynamic>>> Function() load) async {
    final prefs = await SharedPreferences.getInstance();
    final k = 'cache:${_db.auth.currentUser?.id}:$key';
    try {
      final rows = await load().timeout(const Duration(seconds: 8));
      await prefs.setString(k, jsonEncode(rows));
      Outbox.offline.value = false;
      return rows;
    } catch (e) {
      final raw = prefs.getString(k);
      if (raw == null || !isNetworkError(e)) rethrow;
      Outbox.offline.value = true;
      return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    }
  }

  /// [key] is a UUID created once per user action and reused on every retry.
  Future<String> post({
    required String key,
    required TxnKind kind,
    required String accountId,
    required int amount,
    required DateTime date,
    String? categoryId,
    String? note,
    String? toAccountId,
    int? toAmount,
    int fee = 0,
    String? refundOf,
    List<String> tags = const [],
  }) async {
    await _send('post_transaction', {
        'p_key': key,
        'p_kind': kind.name,
        'p_account': accountId,
        'p_amount': amount,
        'p_date': date.toIso8601String().substring(0, 10),
        'p_category': categoryId,
        'p_note': note,
        'p_to_account': toAccountId,
        'p_to_amount': toAmount,
        'p_fee': fee,
        'p_refund_of': refundOf,
    });
    if (tags.isNotEmpty) await setTags(key, tags);
    return key; // the request key; a queued write has no transaction id yet
  }

  /// One expense divided across categories; parts are (minor units, category id).
  Future<String> postSplit({
    required String key,
    required String accountId,
    required DateTime date,
    required List<(int, String?)> parts,
    String? note,
    List<String> tags = const [],
  }) async {
    await _send('post_split', {
      'p_key': key,
      'p_account': accountId,
      'p_date': date.toIso8601String().substring(0, 10),
      'p_note': note,
      'p_parts': [
        for (final (amount, category) in parts)
          {'amount': amount, 'category_id': category},
      ],
    });
    if (tags.isNotEmpty) await setTags(key, tags);
    return key;
  }

  /// [ref] is a transaction id, or the key it was posted with.
  Future<void> setTags(String ref, List<String> tags) =>
      _send('set_tags', {'p_ref': ref, 'p_tags': tags});

  Future<void> reverse(String key, String txnId) =>
      _send('reverse_transaction', {'p_key': key, 'p_txn': txnId});

  Future<List<Map<String, dynamic>>> balances({bool archived = false}) =>
      _cached('balances:$archived', () {
    final q = _db.from('account_balances').select();
    return (archived
            ? q.not('archived_at', 'is', null)
            : q.isFilter('archived_at', null))
        .order('name', ascending: true);
  });

  String _first(DateTime m) =>
      DateTime(m.year, m.month, 1).toIso8601String().substring(0, 10);

  Future<List<Map<String, dynamic>>> monthlyTotals(DateTime m) =>
      _cached('monthly:${_first(m)}',
          () => _db.from('monthly_totals').select().eq('month', _first(m)));

  Future<List<Map<String, dynamic>>> categoryTotals(DateTime m) =>
      _cached('cattotals:${_first(m)}',
          () => _db.from('category_totals').select().eq('month', _first(m)));

  Future<List<Map<String, dynamic>>> _table(String fn, DateTime from,
          DateTime to, String? account, String? category, String? member) =>
      _cached('$fn:$from:$to:$account:$category:$member', () async {
        final rows = await _db.rpc(fn, params: {
          'p_from': from.toIso8601String().substring(0, 10),
          'p_to': to.toIso8601String().substring(0, 10),
          'p_account': account,
          'p_category': category,
          'p_member': member,
        });
        return (rows as List).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> monthlySeries(int months, String? account) =>
      _cached('series:$months:$account', () async {
        final rows = await _db.rpc('monthly_series',
            params: {'p_months': months, 'p_account': account});
        return (rows as List).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> periodTotals(DateTime from, DateTime to,
          String? account, String? category, [String? member]) =>
      _table('period_totals', from, to, account, category, member);

  Future<List<Map<String, dynamic>>> periodCategories(DateTime from, DateTime to,
          String? account, String? category, [String? member]) =>
      _table('period_categories', from, to, account, category, member);

  // Households need a connection: joining and sharing change who can see what.
  Future<List<Map<String, dynamic>>> households() => _cached('households',
      () => _db.from('households').select().order('name', ascending: true));

  Future<List<Map<String, dynamic>>> householdPeople(String id) async =>
      ((await _db.rpc('household_people', params: {'p_household': id})) as List)
          .cast<Map<String, dynamic>>();

  Future<void> createHousehold(String name) =>
      _db.rpc('create_household', params: {'p_name': name});

  Future<String> createInvite(String householdId) async =>
      await _db.rpc('create_invite', params: {'p_household': householdId})
          as String;

  Future<void> joinHousehold(String code) =>
      _db.rpc('join_household', params: {'p_code': code});

  Future<void> leaveHousehold(String id) =>
      _db.rpc('leave_household', params: {'p_household': id});

  /// A null household makes the account private again.
  Future<void> shareAccount(String accountId, String? householdId) => _db
      .rpc('share_account',
          params: {'p_account': accountId, 'p_household': householdId});

  Future<List<Map<String, dynamic>>> members() => _cached('members',
      () => _db.from('members').select().order('name', ascending: true));

  Future<void> addMember(String name) =>
      _db.from('members').insert({'name': name});

  Future<void> deleteMember(String id) =>
      _db.from('members').delete().eq('id', id);

  /// Merchant (expenses), payment method and income source; [ref] is a
  /// transaction id or the key it was posted with.
  Future<void> setDetails(
          String ref, String merchant, String? method, String source) =>
      _send('set_details', {
        'p_ref': ref,
        'p_merchant': merchant,
        'p_method': method,
        'p_source': source,
      });

  /// [ref] is a transaction id, or the key it was posted with.
  Future<void> setMember(String ref, String? memberId, bool shared) =>
      _send('set_member',
          {'p_ref': ref, 'p_member': memberId, 'p_shared': shared});

  Future<List<Map<String, dynamic>>> categories() => _cached('categories',
      () => _db.from('categories').select().order('name', ascending: true));

  Future<void> editTransaction(
          String id, String? categoryId, String? note, DateTime date) =>
      _send('edit_transaction', {
        'p_txn': id,
        'p_category': categoryId,
        'p_note': note,
        'p_date': date.toIso8601String().substring(0, 10),
      });

  /// Same account, type, amount and day as an existing, unreversed entry.
  /// Offline (or on any error) the check is skipped.
  Future<bool> hasDuplicate(
      String accountId, TxnKind kind, int amount, DateTime date) async {
    try {
      final rows = await _db
          .from('history')
          .select('id')
          .eq('account_id', accountId)
          .eq('kind', kind.name)
          .eq('amount', kind == TxnKind.expense ? -amount : amount)
          .eq('occurred_on', date.toIso8601String().substring(0, 10))
          .eq('reversed', false)
          .limit(1)
          .timeout(const Duration(seconds: 5));
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> audit(String txnId) =>
      _db.from('transaction_audit').select().eq('txn_id', txnId).order('changed_at');

  Future<List<Map<String, dynamic>>> goals() => _cached('goals',
      () => _db.from('goals').select().order('created_at', ascending: true));

  Future<void> addGoal(String name, String accountId, int target, DateTime? due) =>
      _db.from('goals').insert({
        'name': name,
        'account_id': accountId,
        'target': target,
        'due_on': due?.toIso8601String().substring(0, 10),
      });

  Future<void> deleteGoal(String id) => _db.from('goals').delete().eq('id', id);

  Future<List<Map<String, dynamic>>> budgets() =>
      _cached('budgets', () => _db.from('budgets').select());

  Future<void> setBudget(String categoryId, String currency, int? limit) =>
      limit == null
          ? _db
              .from('budgets')
              .delete()
              .eq('category_id', categoryId)
              .eq('currency', currency)
          : _db.from('budgets').upsert({
              'category_id': categoryId,
              'currency': currency,
              'monthly_limit': limit,
            }, onConflict: 'user_id,category_id,currency');

  Future<List<Map<String, dynamic>>> rules() => _cached(
      'rules',
      () => _db.from('recurring_rules').select().order('start_on', ascending: true));

  Future<void> addRule(String kind, String accountId, int amount,
          String? categoryId, String? note, String every, DateTime start) =>
      _db.from('recurring_rules').insert({
        'kind': kind,
        'account_id': accountId,
        'amount': amount,
        'category_id': categoryId,
        'note': note,
        'every': every,
        'start_on': start.toIso8601String().substring(0, 10),
      });

  Future<void> setRuleActive(String id, bool active) => _db
      .from('recurring_rules')
      .update({'active': active, if (active) 'last_error': null}).eq('id', id);

  Future<void> deleteRule(String id) =>
      _db.from('recurring_rules').delete().eq('id', id);

  /// Posts due occurrences; returns how many. Needs a connection.
  Future<int> runRecurring() async {
    try {
      return await _db.rpc('run_recurring') as int;
    } catch (_) {
      return 0;
    }
  }

  Future<List<Map<String, dynamic>>> attachments(String txnId) => _db
      .from('attachments')
      .select()
      .eq('txn_id', txnId)
      .order('created_at', ascending: true);

  /// Uploads a JPEG receipt, then links it; removes the file if linking fails.
  Future<void> addAttachment(String txnId, Uint8List bytes) async {
    final path = '${_db.auth.currentUser!.id}/${const Uuid().v4()}.jpg';
    final files = _db.storage.from('receipts');
    await files.uploadBinary(path, bytes,
        fileOptions: const FileOptions(contentType: 'image/jpeg'));
    try {
      await _db.from('attachments').insert({'txn_id': txnId, 'path': path});
    } catch (_) {
      await files.remove([path]);
      rethrow;
    }
  }

  Future<void> deleteAttachment(Map<String, dynamic> a) async {
    await _db.from('attachments').delete().eq('id', a['id']);
    await _db.storage.from('receipts').remove([a['path']]);
  }

  Future<String> attachmentUrl(String path) =>
      _db.storage.from('receipts').createSignedUrl(path, 600);

  Future<int> openingBalance(String accountId, DateTime from) async =>
      await _db.rpc('account_opening', params: {
        'p_account': accountId,
        'p_from': from.toIso8601String().substring(0, 10),
      }) as int;

  Future<List<Map<String, dynamic>>> statementRows(
          String accountId, DateTime from, DateTime to) =>
      _db
          .from('history')
          .select()
          .eq('account_id', accountId)
          .gte('occurred_on', from.toIso8601String().substring(0, 10))
          .lte('occurred_on', to.toIso8601String().substring(0, 10))
          .order('occurred_on', ascending: true)
          .order('created_at', ascending: true)
          .order('id', ascending: true)
          .limit(1000);

  /// Stores the profile picture and returns its path.
  Future<String> uploadAvatar(Uint8List bytes) async {
    final path = '${_db.auth.currentUser!.id}/avatar.jpg';
    await _db.storage.from('avatars').uploadBinary(path, bytes,
        fileOptions:
            const FileOptions(contentType: 'image/jpeg', upsert: true));
    return path;
  }

  Future<String> avatarUrl(String path) =>
      _db.storage.from('avatars').createSignedUrl(path, 3600);

  Future<void> rename(String id, String name) =>
      _db.from('accounts').update({'name': name}).eq('id', id);

  Future<void> updateAccount(String id, String name, String description,
          int? color, String? icon) =>
      _db.from('accounts').update({
        'name': name,
        'description': description.isEmpty ? null : description,
        'color': color,
        'icon': icon,
      }).eq('id', id);

  Future<String> addCategory(String kind, String name, String? parentId) async {
    final row = await _db
        .from('categories')
        .insert({'kind': kind, 'name': name, 'parent_id': parentId})
        .select('id')
        .single();
    return row['id'] as String;
  }

  Future<List<Map<String, dynamic>>> history({
    String? kind,
    String search = '',
    String? accountId,
    DateTime? from,
    DateTime? to,
    String? currency,
    int? minSize,
    int? maxSize,
    List<String>? accountIds,
    String? memberId,
    int offset = 0,
  }) {
    Future<List<Map<String, dynamic>>> load() => _history(
        memberId: memberId,
        accountIds: accountIds,
        currency: currency,
        minSize: minSize,
        maxSize: maxSize,
        kind: kind,
        search: search,
        accountId: accountId,
        from: from,
        to: to,
        offset: offset);
    // Only the first unsearched page is kept for offline use.
    return offset == 0 && search.trim().isEmpty
        ? _cached('history:$kind:$accountId:$from:$to:$currency:$minSize:$maxSize:${accountIds?.join(',')}:$memberId', load)
        : load();
  }

  Future<List<Map<String, dynamic>>> _history({
    String? kind,
    String search = '',
    String? accountId,
    DateTime? from,
    DateTime? to,
    String? currency,
    int? minSize,
    int? maxSize,
    List<String>? accountIds,
    String? memberId,
    int offset = 0,
  }) {
    String day(DateTime d) => d.toIso8601String().substring(0, 10);
    var q = _db.from('history').select();
    if (kind != null) q = q.eq('kind', kind);
    if (accountId != null) q = q.eq('account_id', accountId);
    if (from != null) q = q.gte('occurred_on', day(from));
    if (to != null) q = q.lte('occurred_on', day(to));
    if (currency != null) q = q.eq('currency', currency);
    if (accountIds != null) q = q.inFilter('account_id', accountIds);
    if (memberId != null) q = q.eq('member_id', memberId);
    if (minSize != null) q = q.gte('size', minSize);
    if (maxSize != null) q = q.lte('size', maxSize);
    final term = search.trim().replaceAll(RegExp(r'[%_\\,(){}"]'), ' ').trim();
    if (term.isNotEmpty) {
      q = q.or('note.ilike.%$term%,merchant.ilike.%$term%,'
          'source.ilike.%$term%,tags.cs.{${term.toLowerCase()}}');
    }
    return q
        .order('occurred_on')
        .order('created_at')
        .order('id')
        .order('account_id')
        .range(offset, offset + 49);
  }

  Future<void> createAccount(String id, String name, String type,
          String currency, int opening) =>
      _send('create_account', {
        'p_id': id,
        'p_name': name,
        'p_type': type,
        'p_currency': currency,
        'p_opening': opening,
        'p_date': DateTime.now().toIso8601String().substring(0, 10),
      });

  Future<void> setArchived(String id, bool archived) =>
      _db.from('accounts').update({
        'archived_at':
            archived ? DateTime.now().toUtc().toIso8601String() : null,
      }).eq('id', id);
}
