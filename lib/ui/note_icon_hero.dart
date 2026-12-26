import 'package:flutter/material.dart';

import 'theme.dart';

String noteIconHeroTag(String noteId) => 'nexus-note-icon:$noteId';

class NoteIconHero extends StatelessWidget {
  const NoteIconHero({
    super.key,
    required this.noteId,
    required this.icon,
  });

  final String noteId;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return HeroMode(
      enabled: !MediaQuery.of(context).disableAnimations,
      child: Hero(
        tag: noteIconHeroTag(noteId),
        child: Material(
          color: Colors.transparent,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Icon(icon, size: 22, color: AppColors.accent),
            ),
          ),
        ),
      ),
    );
  }
}
