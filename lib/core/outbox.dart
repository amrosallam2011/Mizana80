import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'strings.dart';

/// True for failures where the server never answered (offline, timeout).
bool isNetworkError(Object e) =>
    e is! PostgrestException &&
    e is! AuthException &&
    e is! FormatException &&
    e is! StateError;

/// Ledger writes made offline wait here, in order, and are replayed later.
/// Every write carries its own idempotency key, so replaying is safe even if
/// an earlier attempt reached the server and only the reply was lost.
class Outbox {
  Outbox._();
  static final pending = ValueNotifier<int>(0);
  static final failed = ValueNotifier<int>(0);
  static final synced = ValueNotifier<int>(0); // bumps after each upload
  static final offline = ValueNotifier<bool>(false); // showing saved data
  static Timer? _timer;
  static bool _flushing = false;

  static String? get _uid => Supabase.instance.client.auth.currentUser?.id;

  static Future<List<Map<String, dynamic>>> _read(String name) async {
    final raw = (await SharedPreferences.getInstance()).getString('$name:$_uid');
    return raw == null ? [] : (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  static Future<void> _write(String name, List<Map<String, dynamic>> ops) async =>
      (await SharedPreferences.getInstance())
          .setString('$name:$_uid', jsonEncode(ops));

  static Future<int> get length async => (await _read('outbox')).length;

  static Future<void> enqueue(String rpc, Map<String, dynamic> params) async {
    final ops = await _read('outbox')..add({'rpc': rpc, 'params': params});
    await _write('outbox', ops);
    pending.value = ops.length;
  }

  static Future<void> discardFailed() async {
    await _write('failed', []);
    failed.value = 0;
  }

  static void start() {
    stop();
    () async {
      pending.value = (await _read('outbox')).length;
      failed.value = (await _read('failed')).length;
      await flush();
    }();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => flush());
  }

  static void stop() => _timer?.cancel();

  static Future<void> flush() async {
    if (_flushing || _uid == null) return;
    _flushing = true;
    var sent = 0;
    try {
      while (true) {
        final ops = await _read('outbox');
        if (ops.isEmpty) break;
        try {
          await Supabase.instance.client
              .rpc(ops.first['rpc'], params: ops.first['params'])
              .timeout(const Duration(seconds: 8));
        } on PostgrestException catch (e) {
          // 5xx and an expired token are temporary; anything else was refused.
          final temporary =
              (int.tryParse(e.code ?? '') ?? 0) >= 500 || e.code == 'PGRST301';
          if (temporary) break;
          await _write('failed', [...await _read('failed'), ops.first]);
        } catch (_) {
          break; // still offline, try again later
        }
        ops.removeAt(0);
        await _write('outbox', ops);
        sent++;
      }
    } finally {
      _flushing = false;
      pending.value = (await _read('outbox')).length;
      failed.value = (await _read('failed')).length;
      if (sent > 0) synced.value++;
    }
  }
}

class SyncBanner extends StatelessWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable:
            Listenable.merge([Outbox.pending, Outbox.failed, Outbox.offline]),
        builder: (context, _) {
          final p = Outbox.pending.value, f = Outbox.failed.value;
          if (p == 0 && f == 0 && !Outbox.offline.value) {
            return const SizedBox.shrink();
          }
          return Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (Outbox.offline.value) Text(context.tr('offlineData')),
                    if (p > 0) Text('${context.tr('pending')}: $p'),
                    if (f > 0)
                      Row(children: [
                        Expanded(child: Text('${context.tr('failedOps')}: $f')),
                        TextButton(
                            onPressed: Outbox.discardFailed,
                            child: Text(context.tr('discard'))),
                      ]),
                  ]),
            ),
          );
        },
      );
}
