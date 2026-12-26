import 'dart:async';

import 'package:flutter/material.dart';

import 'data/db_location.dart';
import 'data/repository.dart';
import 'services/reminder_service.dart';
import 'ui/galaxy_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await openAppDatabase();
  final repo = Repository(database)..seedIfEmpty();
  repo.archiveFinished();
  await ReminderService.instance.init(repo);
  unawaited(ReminderService.instance.sync(repo));
  runApp(SecondBrainApp(repo: repo));
}

class SecondBrainApp extends StatelessWidget {
  const SecondBrainApp({super.key, required this.repo});

  final Repository repo;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nexus',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: GalaxyPage(repo: repo),
    );
  }
}
