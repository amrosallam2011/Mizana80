import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'pure.dart';

/// Local notifications for upcoming bills (a few days ahead) and expected
/// income (on the day), built from the user's active recurring rules.
/// Notifications are scheduled on the phone, so they work offline, and they
/// never include amounts because lock screens are visible to others.
class Reminders {
  Reminders._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static final enabled = ValueNotifier<bool>(false);
  static final daysBefore = ValueNotifier<int>(1); // 0, 1 or 3

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    enabled.value = prefs.getBool('remind_on') ?? false;
    final d = prefs.getInt('remind_days') ?? 1;
    daysBefore.value = const [0, 1, 3].contains(d) ? d : 1;
  }

  static Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ));
    _ready = true;
  }

  /// Asks for permission and switches reminders on; false if it was refused.
  static Future<bool> enable() async {
    await _init();
    final android = await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    final ios = await _plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    final granted = (android ?? ios ?? true) == true;
    if (!granted) return false;
    enabled.value = true;
    await (await SharedPreferences.getInstance()).setBool('remind_on', true);
    return true;
  }

  static Future<void> disable() async {
    enabled.value = false;
    await (await SharedPreferences.getInstance()).setBool('remind_on', false);
    await _init();
    await _plugin.cancelAll();
  }

  static Future<void> setDaysBefore(int days) async {
    daysBefore.value = days;
    await (await SharedPreferences.getInstance()).setInt('remind_days', days);
  }

  /// Replaces all scheduled reminders with the next three occurrences of each
  /// active rule, at 9:00 local time. Titles are passed in already translated.
  static Future<void> reschedule(
    List<Map<String, dynamic>> rules, {
    required String billTitle,
    required String incomeTitle,
  }) async {
    if (!enabled.value) return;
    await _init();
    await _plugin.cancelAll();
    final now = DateTime.now();
    const details = NotificationDetails(
      android: AndroidNotificationDetails('bills', 'Bills and income'),
      iOS: DarwinNotificationDetails(),
    );
    for (final rule in rules) {
      if (rule['active'] != true) continue;
      final income = rule['kind'] == 'income';
      // A stable id per rule and occurrence keeps rescheduling idempotent.
      final base = ((rule['id'] as String).hashCode & 0x1fffffff) << 2;
      for (var k = 0; k < 3; k++) {
        final due = nextDue({...rule, 'done': (rule['done'] as int) + k});
        final day = due.day - (income ? 0 : daysBefore.value);
        final when = DateTime(due.year, due.month, day, 9);
        if (!when.isAfter(now)) continue;
        await _plugin.zonedSchedule(
          base | k,
          income ? incomeTitle : billTitle,
          (rule['note'] as String?) ?? '',
          tz.TZDateTime.from(when, tz.UTC), // same instant as 9:00 local
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    }
  }
}
