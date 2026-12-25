import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_lock.dart';
import '../../core/ledger.dart';
import '../../core/reminders.dart';
import '../../core/strings.dart';
import '../../core/theme_settings.dart';
import '../budgets/budgets_screen.dart';
import '../goals/goals_screen.dart';
import '../household/household_screen.dart';
import '../members/members_screen.dart';
import '../recurring/recurring_screen.dart';

const _currencies = ['USD', 'EUR', 'GBP', 'SAR', 'AED', 'EGP', 'KWD', 'JOD'];

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _auth = Supabase.instance.client.auth;
  late final Map<String, dynamic> _meta = _auth.currentUser?.userMetadata ?? {};
  late final _name = TextEditingController(text: _meta['display_name']);
  late final _phone = TextEditingController(text: _meta['phone']);
  late String _currency = _currencies.contains(_meta['currency'])
      ? _meta['currency']
      : _currencies.first;
  bool _pin = false, _bio = false;
  static const _zones = [
    'UTC', 'Asia/Dubai', 'Asia/Riyadh', 'Asia/Kuwait', 'Asia/Qatar',
    'Africa/Cairo', 'Asia/Amman', 'Europe/London', 'Europe/Paris',
    'America/New_York', 'America/Los_Angeles', 'Asia/Singapore',
  ];
  late String _zone =
      _zones.contains(_meta['timezone']) ? _meta['timezone'] : 'UTC';
  final _repo = LedgerRepository(Supabase.instance.client);
  late Future<String?> _avatar = _loadAvatar();

  Future<String?> _loadAvatar() async {
    final path = _auth.currentUser?.userMetadata?['avatar'];
    if (path == null) return null;
    try {
      return await _repo.avatarUrl(path);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickAvatar() async {
    final photo = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 512, imageQuality: 80);
    if (photo == null) return;
    await _guard(() async {
      final path = await _repo.uploadAvatar(await photo.readAsBytes());
      await _auth.updateUser(UserAttributes(data: {'avatar': path}));
      if (mounted) setState(() => _avatar = _loadAvatar());
    });
  }

  @override
  void initState() {
    super.initState();
    () async {
      final p = await AppLock.enabled, b = await AppLock.biometric;
      if (mounted) {
        setState(() {
          _pin = p;
          _bio = b;
        });
      }
    }();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _resync() async {
    final bill = context.tr('billDue'), income = context.tr('incomeDue');
    try {
      await Reminders.reschedule(await _repo.rules(),
          billTitle: bill, incomeTitle: income);
    } catch (_) {
      if (mounted) _say('failed');
    }
  }

  void _say(String key) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(context.tr(key))));

  Future<void> _guard(Future<void> Function() action, [String? done]) async {
    try {
      await action();
      if (mounted && done != null) _say(done);
    } catch (_) {
      if (mounted) _say('failed');
    }
  }

  Future<String?> _askPin() {
    final a = TextEditingController(), b = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        content: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
          for (final (ctl, label) in [(a, 'enterPin'), (b, 'confirmPin')])
            TextField(
              controller: ctl,
              obscureText: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: c.tr(label)),
            ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(c.tr('cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(
                c,
                RegExp(r'^\d{4,6}$').hasMatch(a.text) && a.text == b.text
                    ? a.text
                    : null),
            child: Text(c.tr('saveProfile')),
          ),
        ],
      ),
    );
  }

  Future<void> _togglePin(bool on) async {
    if (!on) {
      await AppLock.clear();
      return setState(() {
        _pin = false;
        _bio = false;
      });
    }
    final pin = await _askPin();
    if (pin == null) return _say('pinHint');
    await _guard(() async {
      await AppLock.setPin(pin);
      if (mounted) setState(() => _pin = true);
    });
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(c.tr('deleteAsk')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(c.tr('cancel'))),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(c).colorScheme.error),
              onPressed: () => Navigator.pop(c, true),
              child: Text(c.tr('deleteAcc'))),
        ],
      ),
    );
    if (ok != true) return;
    await _guard(() async {
      await Supabase.instance.client.functions.invoke('delete-account');
      await AppLock.clear();
      try {
        await _auth.signOut(scope: SignOutScope.local);
      } catch (_) {}
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('profile'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Center(
            child: FutureBuilder(
              future: _avatar,
              builder: (context, snap) => Tooltip(
                message: context.tr('photo'),
                child: GestureDetector(
                  onTap: _pickAvatar,
                  child: CircleAvatar(
                    radius: 44,
                    backgroundImage:
                        snap.data == null ? null : NetworkImage(snap.data!),
                    child: snap.data == null
                        ? const Icon(Icons.add_a_photo_outlined)
                        : null,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
              controller: _name,
              decoration: InputDecoration(labelText: context.tr('name'))),
          const SizedBox(height: 12),
          TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: context.tr('phone'))),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _currency,
            decoration: InputDecoration(labelText: context.tr('currency')),
            items: [
              for (final c in _currencies)
                DropdownMenuItem(value: c, child: Text(c)),
            ],
            onChanged: (v) => _currency = v!,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _zone,
            decoration: InputDecoration(labelText: context.tr('timezone')),
            items: [
              for (final z in _zones) DropdownMenuItem(value: z, child: Text(z)),
            ],
            onChanged: (v) => _zone = v!,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _guard(
                () => _auth.updateUser(UserAttributes(data: {
                      'display_name': _name.text.trim(),
                      'phone': _phone.text.trim(),
                      'currency': _currency,
                      'timezone': _zone,
                    })),
                'done'),
            child: Text(context.tr('saveProfile')),
          ),
          const Divider(height: 40),
          SwitchListTile(
              title: Text(context.tr('pinOn')),
              value: _pin,
              onChanged: _togglePin),
          if (_pin)
            SwitchListTile(
              title: Text(context.tr('bioOn')),
              value: _bio,
              onChanged: (v) async {
                final ok = await AppLock.setBiometric(v);
                if (!mounted) return;
                ok ? setState(() => _bio = v) : _say('failed');
              },
            ),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(context.tr('language')),
            trailing: Text(context.isArabic ? 'English' : 'العربية'),
            onTap: () => appLocale.value = Locale(context.isArabic ? 'en' : 'ar'),
          ),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: Text(context.tr('appearance')),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ValueListenableBuilder(
              valueListenable: ThemeSettings.mode,
              builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(context.tr('themeSystem'))),
                  ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(context.tr('themeLight'))),
                  ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(context.tr('themeDark'))),
                ],
                selected: {mode},
                onSelectionChanged: (s) => ThemeSettings.setMode(s.first),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: ValueListenableBuilder(
              valueListenable: ThemeSettings.accent,
              builder: (context, accent, _) => Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(context.tr('accent')),
                  for (final c in ThemeSettings.accents)
                    Semantics(
                      button: true,
                      selected: accent == c,
                      label: context.tr('accent'),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => ThemeSettings.setAccent(c),
                        child: CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(c),
                          child: accent == c
                              ? const Icon(Icons.check, size: 16, color: Colors.white)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: Reminders.enabled,
            builder: (context, on, _) => Column(children: [
              SwitchListTile(
                secondary: const Icon(Icons.notifications_outlined),
                title: Text(context.tr('reminders')),
                subtitle: Text(context.tr('remindersHint')),
                value: on,
                onChanged: (v) async {
                  if (!v) return Reminders.disable();
                  if (!await Reminders.enable()) {
                    if (mounted) _say('remindersDenied');
                    return;
                  }
                  await _resync();
                },
              ),
              if (on)
                ListTile(
                  title: Text(context.tr('remindDays')),
                  trailing: ValueListenableBuilder(
                    valueListenable: Reminders.daysBefore,
                    builder: (c, days, _) => DropdownButton<int>(
                      value: days,
                      items: [
                        DropdownMenuItem(value: 0, child: Text(c.tr('sameDay'))),
                        DropdownMenuItem(value: 1, child: Text(c.tr('oneDay'))),
                        DropdownMenuItem(value: 3, child: Text(c.tr('threeDays'))),
                      ],
                      onChanged: (v) async {
                        if (v == null) return;
                        await Reminders.setDaysBefore(v);
                        await _resync();
                      },
                    ),
                  ),
                ),
            ]),
          ),
          ListTile(
            leading: const Icon(Icons.family_restroom),
            title: Text(context.tr('household')),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const HouseholdScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.group_outlined),
            title: Text(context.tr('members')),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const MembersScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: Text(context.tr('goals')),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const GoalsScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.savings_outlined),
            title: Text(context.tr('budgets')),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const BudgetsScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.repeat),
            title: Text(context.tr('recurring')),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const RecurringScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.devices),
            title: Text(context.tr('others')),
            onTap: () => _guard(
                () => _auth.signOut(scope: SignOutScope.others), 'done'),
          ),
          ListTile(
            leading: const Icon(Icons.phonelink_erase),
            title: Text(context.tr('signOutAll')),
            onTap: () async {
              try {
                await _auth.signOut(scope: SignOutScope.global);
              } catch (_) {
                if (mounted) _say('failed');
                return;
              }
              if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: Text(context.tr('signOut')),
            onTap: () async {
              await _auth.signOut();
              if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
          ListTile(
            leading: Icon(Icons.delete_forever,
                color: Theme.of(context).colorScheme.error),
            title: Text(context.tr('deleteAcc'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            onTap: _delete,
          ),
        ]),
      );
}
