import 'dart:convert';
import 'dart:io';
import 'package:learning_core/learning_core.dart';

void main(List<String> args) {
  final dev = args.isNotEmpty && args.first == '--development';
  final files = args.skip(dev ? 1 : 0);
  if (files.isEmpty) {
    stderr.writeln('dart run bin/validate.dart [--development] item.json ...');
    exitCode = 64;
    return;
  }
  try {
    final lessons = files.map((name) {
      final data = jsonDecode(File(name).readAsStringSync());
      if (data is! Map<String, dynamic>) throw const FormatException();
      return Lesson.parse(data, development: dev);
    });
    final bank = QuestionBank(lessons);
    stdout.writeln(
      '${dev ? "development" : "release structure only"}: ${bank.practice.length} practice, ${bank.teaching.length} teaching',
    );
  } on FormatException {
    stderr.writeln('Invalid item, release metadata, or split conflict.');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('Cannot read bank.');
    exitCode = 1;
  }
}
