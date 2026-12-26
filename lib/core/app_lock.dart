import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'strings.dart';

/// Stores a salted PIN hash in the platform keystore. Five wrong tries lock
/// the PIN for five minutes.
class AppLock {
  AppLock._();
  static const _s = FlutterSecureStorage();
  static final _auth = LocalAuthentication();

  static String _hash(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();
  static Future<int> _int(String key) async =>
      int.tryParse(await _s.read(key: key) ?? '') ?? 0;

  static Future<bool> get enabled async => await _s.read(key: 'pin') != null;
  static Future<bool> get biometric async => await _s.read(key: 'bio') == '1';

  static Future<void> setPin(String pin) async {
    final salt = const Uuid().v4();
    await _s.write(key: 'salt', value: salt);
    await _s.write(key: 'pin', value: _hash(pin, salt));
    await _s.write(key: 'fails', value: '0');
  }

  static Future<bool> setBiometric(bool on) async {
    if (on && !await _auth.canCheckBiometrics) return false;
    await _s.write(key: 'bio', value: on ? '1' : '0');
    return true;
  }

  static Future<void> clear() => _s.deleteAll();

  /// 0 = correct, -1 = wrong, above 0 = locked out for that many seconds.
  static Future<int> verify(String pin) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final until = await _int('until');
    if (until > now) return (until - now + 999) ~/ 1000;
    final salt = await _s.read(key: 'salt') ?? '';
    if (_hash(pin, salt) == await _s.read(key: 'pin')) {
      await _s.write(key: 'fails', value: '0');
      return 0;
    }
    final fails = await _int('fails') + 1;
    if (fails >= 5) await _s.write(key: 'until', value: '${now + 300000}');
    await _s.write(key: 'fails', value: '${fails >= 5 ? 0 : fails}');
    return -1;
  }

  static Future<bool> biometricUnlock(String reason) async {
    try {
      return await _auth.authenticate(
          localizedReason: reason,
          options: const AuthenticationOptions(biometricOnly: true));
    } catch (_) {
      return false;
    }
  }
}

/// Covers the app with a PIN screen at start and after 30 seconds in background.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool _locked = true;
  DateTime? _away;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _check() async {
    final on = await AppLock.enabled;
    if (mounted) setState(() => _locked = on);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _away = DateTime.now();
    if (state == AppLifecycleState.resumed && _away != null) {
      if (DateTime.now().difference(_away!).inSeconds > 30) _check();
      _away = null;
    }
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        if (_locked)
          Positioned.fill(
              child: _LockScreen(onUnlock: () => setState(() => _locked = false))),
      ]);
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.onUnlock});
  final VoidCallback onUnlock;
  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final _pin = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _bio() async {
    if (!mounted || !await AppLock.biometric || !mounted) return;
    if (await AppLock.biometricUnlock(context.tr('unlock'))) widget.onUnlock();
  }

  Future<void> _submit() async {
    final r = await AppLock.verify(_pin.text);
    if (!mounted) return;
    if (r == 0) return widget.onUnlock();
    _pin.clear();
    setState(() => _error = r > 0 ? 'lockedOut' : 'wrongPin');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
              const Icon(Icons.lock_outline, size: 48),
              TextField(
                controller: _pin,
                autofocus: true,
                obscureText: true,
                maxLength: 6,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                    labelText: context.tr('enterPin'),
                    errorText: _error == null ? null : context.tr(_error!)),
              ),
              FilledButton(onPressed: _submit, child: Text(context.tr('unlock'))),
              TextButton(
                onPressed: () async {
                  final ar = context.isArabic;
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      content: Text(ar
                          ? '\u0633\u062a\u0628\u062f\u0623 \u0628\u062d\u0633\u0627\u0628 \u062c\u062f\u064a\u062f \u0641\u0627\u0631\u063a \u0648\u0644\u0646 \u062a\u062a\u0645\u0643\u0646 \u0645\u0646 \u0627\u0644\u0648\u0635\u0648\u0644 \u0625\u0644\u0649 \u0628\u064a\u0627\u0646\u0627\u062a\u0643 \u0627\u0644\u062d\u0627\u0644\u064a\u0629.'
                          : 'You will start with a new, empty account and lose access to your current data.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: Text(c.tr('cancel'))),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(ar ? '\u0627\u0644\u0628\u062f\u0621 \u0645\u0646 \u062c\u062f\u064a\u062f' : 'Start over')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await AppLock.clear();
                  await Supabase.instance.client.auth.signOut();
                },
                child: Text(context.isArabic
                    ? '\u0646\u0633\u064a\u062a \u0627\u0644\u0631\u0645\u0632\u061f \u0627\u0644\u0628\u062f\u0621 \u0645\u0646 \u062c\u062f\u064a\u062f'
                    : 'Forgot PIN? Start over'),
              ),
            ]),
          ),
        ),
      );
}
