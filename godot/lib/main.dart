import 'package:flutter/material.dart';

import 'data/database.dart';
import 'data/repository.dart';
import 'ui/galaxy_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.open();
  final repo = Repository(database)..seedIfEmpty();
  runApp(SecondBrainApp(repo: repo));
}

class SecondBrainApp extends StatelessWidget {
  const SecondBrainApp({super.key, required this.repo});

  final Repository repo;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Second brain',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: GalaxyPage(repo: repo),
    );
  }
}
