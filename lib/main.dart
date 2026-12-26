import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/db_location.dart';
import 'data/repository.dart';
import 'services/reminder_service.dart';
import 'ui/galaxy_page.dart';
import 'ui/onboarding_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await openAppDatabase();
  final repo = Repository(database)..seedIfEmpty();
  repo.archiveFinished();
  await ReminderService.instance.init(repo);
  unawaited(ReminderService.instance.sync(repo));
  final preferences = await SharedPreferences.getInstance();
  runApp(SecondBrainApp(
    repo: repo,
    showOnboarding: !(preferences.getBool('onboarding_complete') ?? false),
    onOnboardingComplete: () async {
      await preferences.setBool('onboarding_complete', true);
    },
  ));
}

class SecondBrainApp extends StatelessWidget {
  const SecondBrainApp({
    super.key,
    required this.repo,
    this.showOnboarding = false,
    this.onOnboardingComplete,
  });

  final Repository repo;
  final bool showOnboarding;
  final Future<void> Function()? onOnboardingComplete;

  @override
  Widget build(BuildContext context) {
    Widget home = GalaxyPage(repo: repo);
    if (showOnboarding) {
      final onComplete = onOnboardingComplete;
      if (onComplete == null) {
        throw StateError('Onboarding requires a completion callback.');
      }
      home = OnboardingPage(repo: repo, onComplete: onComplete);
    }

    return MaterialApp(
      title: 'Nexus',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      supportedLocales: const [
        Locale('ru'),
        Locale('en'),
        Locale('pl'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      localeResolutionCallback: (locale, supportedLocales) {
        if (locale != null) {
          for (final supported in supportedLocales) {
            if (supported.languageCode == locale.languageCode) {
              return supported;
            }
          }
        }
        return const Locale('ru');
      },
      home: home,
    );
  }
}
