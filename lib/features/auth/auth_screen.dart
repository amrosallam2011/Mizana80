import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/strings.dart';
import '../../main.dart';

const _redirect = 'mizan://auth';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.recovery = false});
  final bool recovery;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false, _busy = false;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function(GoTrueClient auth) action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String? result;
    try {
      result = await action(Supabase.instance.client.auth);
    } catch (_) {
      result = 'failed';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = result;
      });
    }
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    _run((auth) async {
      final email = _email.text.trim();
      if (widget.recovery) {
        await auth.updateUser(UserAttributes(password: _password.text));
      } else if (_signUp) {
        final r = await auth.signUp(
          email: email,
          password: _password.text,
          emailRedirectTo: _redirect,
          data: {'display_name': _name.text.trim()},
        );
        if (r.session == null) return 'checkEmail';
      } else {
        await auth.signInWithPassword(email: email, password: _password.text);
      }
      return null;
    });
  }

  void _oauth(OAuthProvider provider) => _run((auth) async {
        await auth.signInWithOAuth(provider, redirectTo: _redirect);
        return null;
      });

  void _reset() {
    final email = _email.text.trim();
    if (!email.contains('@')) return setState(() => _message = 'failed');
    _run((auth) async {
      await auth.resetPasswordForEmail(email, redirectTo: _redirect);
      return 'checkEmail';
    });
  }

  Widget _field(TextEditingController c, String label, bool Function(String) ok,
          {bool secret = false, TextInputType? keyboard}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: c,
          obscureText: secret,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: context.tr(label)),
          validator: (v) => ok(v ?? '') ? null : context.tr(label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final recovery = widget.recovery;
    return Scaffold(
      appBar: AppBar(actions: const [LanguageButton()]),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(appName,
                      style: Theme.of(context).textTheme.displaySmall),
                  const SizedBox(height: 24),
                  if (_signUp && !recovery)
                    _field(_name, 'name', (v) => v.trim().isNotEmpty),
                  if (!recovery)
                    _field(_email, 'email', (v) => v.contains('@'),
                        keyboard: TextInputType.emailAddress),
                  _field(_password, 'password', (v) => v.length >= 8,
                      secret: true),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(context.tr(_message!)),
                    ),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(context.tr(recovery
                        ? 'newPassword'
                        : _signUp
                            ? 'signUp'
                            : 'signIn')),
                  ),
                  if (!recovery) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed:
                          _busy ? null : () => _oauth(OAuthProvider.google),
                      child: Text(context.tr('google')),
                    ),
                    OutlinedButton(
                      onPressed:
                          _busy ? null : () => _oauth(OAuthProvider.apple),
                      child: Text(context.tr('apple')),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _signUp = !_signUp),
                      child: Text(context.tr(_signUp ? 'signIn' : 'signUp')),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _reset,
                      child: Text(context.tr('forgot')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
