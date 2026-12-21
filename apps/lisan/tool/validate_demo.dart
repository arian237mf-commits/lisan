import 'dart:convert';
import 'dart:io';
import 'package:lisan/app/script_deck.dart';

Future<void> main() async {
  parseScript(await utf8.decoder.bind(stdin).join());
}
