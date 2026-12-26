import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/ui/galaxy_page.dart';
import 'package:nexus/ui/onboarding_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('onboarding copy follows the selected locale', (tester) async {
    final database = AppDatabase.openInMemory();
    addTearDown(database.close);
    final repo = Repository(database)..seedIfEmpty();

    for (final entry in const {
      'ru': 'Всё важное на своём месте',
      'en': 'Everything has a place',
      'pl': 'Wszystko ma swoje miejsce',
    }.entries) {
      await tester.pumpWidget(MaterialApp(
        locale: Locale(entry.key),
        supportedLocales: const [Locale('ru'), Locale('en'), Locale('pl')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: OnboardingPage(repo: repo, onComplete: () async {}),
      ));
      await tester.pump();
      expect(find.text(entry.value), findsOneWidget);
    }
  });

  testWidgets('onboarding saves completion before opening the map',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final database = AppDatabase.openInMemory();
    addTearDown(database.close);
    final repo = Repository(database)..seedIfEmpty();

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: const [Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: OnboardingPage(
        repo: repo,
        onComplete: () async {
          await preferences.setBool('onboarding_complete', true);
        },
      ),
    ));

    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));

    expect(preferences.getBool('onboarding_complete'), isTrue);
    expect(find.byType(GalaxyPage), findsOneWidget);
  });
}
