// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/main.dart';

void main() {
  testWidgets('Nexus root builds with an in-memory repository', (
    WidgetTester tester,
  ) async {
    final database = AppDatabase.openInMemory();
    addTearDown(database.close);
    final repo = Repository(database)..seedIfEmpty();

    await tester.pumpWidget(SecondBrainApp(repo: repo));

    expect(
      find.byWidgetPredicate(
        (widget) => widget is MaterialApp && widget.title == 'Nexus',
      ),
      findsOneWidget,
    );
  });

  testWidgets('tapping the visualization dismisses search focus after menu', (
    WidgetTester tester,
  ) async {
    final database = AppDatabase.openInMemory();
    addTearDown(database.close);
    final repo = Repository(database)..seedIfEmpty();

    await tester.pumpWidget(SecondBrainApp(repo: repo));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    final search = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == 'Найти заметку',
    );
    await tester.tap(search);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.byTooltip('Меню'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки').last);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(24, 320));
    await tester.pump();

    expect(tester.testTextInput.isVisible, isFalse);
  });
}
