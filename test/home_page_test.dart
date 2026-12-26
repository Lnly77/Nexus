import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/ui/home_page.dart';

void main() {
  testWidgets('search results animate as notes are inserted and removed',
      (tester) async {
    final database = AppDatabase.openInMemory();
    addTearDown(database.close);
    final repo = Repository(database)..seedIfEmpty();
    final classId = repo.classes().first.id;

    await tester.pumpWidget(MaterialApp(home: HomePage(repo: repo)));
    expect(find.text('Ничего не найдено'), findsOneWidget);

    repo.saveNote(title: 'Alpha note', body: '', primaryClassId: classId);
    repo.saveNote(title: 'Beta note', body: '', primaryClassId: classId);
    await tester.enterText(find.byType(TextField), 'Alpha');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Alpha note'), findsOneWidget);
    expect(find.text('Beta note'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Beta');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Alpha note'), findsNothing);
    expect(find.text('Beta note'), findsOneWidget);
  });

  testWidgets('search ranking animates reordering of matching notes',
      (tester) async {
    final database = AppDatabase.openInMemory();
    addTearDown(database.close);
    final repo = Repository(database)..seedIfEmpty();
    final classId = repo.classes().first.id;
    repo.saveNote(title: 'Alpha alpha beta', body: '', primaryClassId: classId);
    repo.saveNote(title: 'Alpha beta beta', body: '', primaryClassId: classId);

    await tester.pumpWidget(MaterialApp(home: HomePage(repo: repo)));
    await tester.enterText(find.byType(TextField), 'alpha');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final repeatedAlpha = find.text('Alpha alpha beta');
    final repeatedBeta = find.text('Alpha beta beta');
    expect(tester.getTopLeft(repeatedAlpha).dy,
        lessThan(tester.getTopLeft(repeatedBeta).dy));

    await tester.enterText(find.byType(TextField), 'beta');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(repeatedBeta).dy,
        lessThan(tester.getTopLeft(repeatedAlpha).dy));
  });
}
