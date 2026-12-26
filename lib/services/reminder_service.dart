import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/repository.dart';
import '../domain/reminder_planner.dart';

/// Schedules the system notifications for notes with dates.
///
/// The operating system fires them, so they arrive when the app is closed.
/// The plan is rebuilt on every start and after every change.
/// Supported on Android, iOS and macOS. Windows and Linux have no scheduled
/// notifications in the plugin: use the "soon" screen there.
class ReminderService {
  ReminderService._();
  static final instance = ReminderService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Bumped when a notification button changed a note, so open screens reload.
  final changes = ValueNotifier<int>(0);

  bool get supported =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  Future<void> init(Repository repo) async {
    if (!supported || _ready) return;
    try {
      tzdata.initializeTimeZones();
      const mac = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: mac,
          macOS: mac,
        ),
        onDidReceiveNotificationResponse: (r) => _onResponse(repo, r),
      );
      _ready = true;
      // The app may have been started by a tap on a notification button.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final first = launch?.notificationResponse;
      if (launch?.didNotificationLaunchApp == true && first != null)
        _onResponse(repo, first);
    } catch (_) {
      _ready = false;
    }
  }

  /// The "Done" and "Snooze" buttons of a notification.
  void _onResponse(Repository repo, NotificationResponse r) {
    final id = r.payload;
    if (id == null) return;
    if (r.actionId == 'done') {
      repo.completeNote(id);
    } else if (r.actionId == 'snooze') {
      repo.snoozeNote(id, DateTime.now().add(const Duration(hours: 1)));
    } else {
      return;
    }
    changes.value++;
    unawaited(sync(repo));
  }

  /// Asks the user for permission to show notifications. Call it when the user
  /// first saves a note with a date, not at start-up.
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null)
        return await android.requestNotificationsPermission() ?? false;
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null)
        return await ios.requestPermissions(
                alert: true, badge: true, sound: true) ??
            false;
      final mac = _plugin.resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin>();
      if (mac != null)
        return await mac.requestPermissions(
                alert: true, badge: true, sound: true) ??
            false;
    } catch (_) {}
    return false;
  }

  /// Replaces all scheduled notifications with the current plan. Returns how
  /// many were scheduled.
  Future<int> sync(Repository repo) async {
    if (!_ready) return 0;
    try {
      final dated = repo.datedNotes();
      final plan = ReminderPlanner.plan(
        notes: dated,
        leadFor: repo.effectiveLeadMinutes,
        now: DateTime.now(),
      );
      await _plugin.cancelAll();
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'reminders',
          'Напоминания',
          channelDescription: 'Напоминания о событиях из заметок',
          importance: Importance.high,
          priority: Priority.high,
          actions: [
            AndroidNotificationAction('done', 'Выполнено',
                showsUserInterface: true),
            AndroidNotificationAction('snooze', 'Отложить на час',
                showsUserInterface: true),
          ],
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      );
      for (final p in plan) {
        await _plugin.zonedSchedule(
          p.id,
          p.title,
          p.body,
          // The instant is what matters; UTC avoids any time zone lookups.
          tz.TZDateTime.from(p.at, tz.UTC),
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: p.noteId,
        );
      }
      return plan.length;
    } catch (_) {
      return 0;
    }
  }
}
