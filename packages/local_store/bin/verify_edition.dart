import 'dart:convert';
import 'dart:io';
import 'package:local_store/local_store.dart';

List<int> read(String name, int limit) {
  final file = File(name);
  if (FileSystemEntity.typeSync(name, followLinks: false) !=
          FileSystemEntityType.file ||
      file.lengthSync() > limit) {
    throw const FormatException();
  }
  return file.readAsBytesSync();
}

void main(List<String> args) {
  if (args.length < 2 || args.length > 3) {
    stderr.writeln(
      'dart run bin/verify_edition.dart REVIEW.json SOURCE.json [MAPPING.json]',
    );
    exitCode = 64;
    return;
  }
  try {
    final pin = jsonDecode(utf8.decode(read(args[0], 65536)));
    if (pin is! Map) throw const FormatException();
    final source = read(args[1], 32 * 1024 * 1024);
    List<int>? links;
    if (args.length == 3) {
      try {
        links = read(args[2], 32 * 1024 * 1024);
      } on FileSystemException {
        links = null;
      } on FormatException {
        links = null;
      }
    }
    final result = EditionReview.check(pin, source, links);
    stdout.writeln(
      jsonEncode({
        'structuralOnly': true,
        'references': result.hidden.length + result.links.length,
        'aligned': result.links.length,
        'hidden': result.hidden,
      }),
    );
    if (result.hidden.isNotEmpty) exitCode = 2;
  } on FileSystemException {
    stderr.writeln('Cannot read local source or review file.');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('Rejected source, edition pin, size or permissions.');
    exitCode = 1;
  }
}
