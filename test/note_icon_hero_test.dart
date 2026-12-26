import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/ui/note_icon_hero.dart';

void main() {
  testWidgets(
      'note icon hero uses a stable note tag and respects reduce motion',
      (tester) async {
    for (final reduceMotion in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: const Scaffold(
            body: NoteIconHero(noteId: 'note-1', icon: Icons.event),
          ),
        ),
      ));

      final hero = tester.widget<Hero>(find.byType(Hero));
      final mode = tester.widget<HeroMode>(find.byType(HeroMode));
      expect(hero.tag, 'nexus-note-icon:note-1');
      expect(mode.enabled, !reduceMotion);
    }
  });
}
