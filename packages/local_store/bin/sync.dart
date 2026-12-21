import 'dart:convert';
import 'dart:io';
import 'package:local_store/sync_server.dart';
import 'package:local_store/local_store.dart';
import 'package:learning_core/learning_core.dart';

Future<void> main(List<String> args) async {
  if (args.length != 3) throw ArgumentError('owner database-path grants-path');
  final file = File(args[2]);
  final log = await openLog(args[1]);
  final hub = SyncHub(log, args[0]);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8787);
  server.listen(
    syncHandler((token) {
      if (token.length < 32) return null;
      final config = jsonDecode(file.readAsStringSync());
      if (config['owner'] != args[0]) return null;
      final device = config['devices'][token];
      return device is String ? hub.grant(device) : null;
    }),
  );
}
