import 'dart:io';
import 'package:local_store/local_store.dart';
import 'contract.dart';

Future<void> main(List<String> args) async {
  final s = await openLog(args.single);
  await s.begin(plan);
  await s.appendOnce(event('saved', 0));
  await s.appendOnce(event('pending', 1), afterInsert: () => exit(83));
}
