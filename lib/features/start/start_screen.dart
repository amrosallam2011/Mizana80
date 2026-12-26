import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/strings.dart';
import '../../main.dart';

/// Shown only while the app has no session. There is no login: the first launch
/// creates an anonymous account on this device, and the rest of the app (which
/// relies on a signed-in user for its access rules) works unchanged.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});
  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await Supabase.instance.client.auth.signInAnonymously();
      // The auth stream then switches the app to the dashboard.
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isArabic;
    return Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
          Text(appName, style: Theme.of(context).textTheme.displaySmall),
          if (_failed) ...[
            Text(ar
                ? '\u062a\u0639\u0630\u0651\u0631 \u0627\u0644\u0627\u062a\u0635\u0627\u0644. \u062a\u062d\u0642\u0642 \u0645\u0646 \u0627\u0644\u0625\u0646\u062a\u0631\u0646\u062a \u062b\u0645 \u062d\u0627\u0648\u0644 \u0645\u062c\u062f\u062f\u0627\u064b.'
                : 'Couldn\u2019t connect. Check your internet connection and try again.'),
            FilledButton(
              onPressed: () {
                setState(() => _failed = false);
                _start();
              },
              child: Text(ar ? '\u062d\u0627\u0648\u0644 \u0645\u062c\u062f\u062f\u0627\u064b' : 'Try again'),
            ),
          ] else
            const CircularProgressIndicator(),
        ]),
      ),
    );
  }
}
