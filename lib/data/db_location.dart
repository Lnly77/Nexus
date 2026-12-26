import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'database.dart';

/// Opens the app's database in its documents folder. The only place that
/// needs Flutter plugins, so the database code itself stays pure Dart.
Future<AppDatabase> openAppDatabase() async {
  final dir = await getApplicationDocumentsDirectory();
  final file = File(p.join(dir.path, 'nexus.db'));
  // The app used to be called Second Brain: take over its database file.
  final old = File(p.join(dir.path, 'second_brain.db'));
  if (!await file.exists() && await old.exists()) await old.rename(file.path);
  return AppDatabase.openFile(file.path);
}
