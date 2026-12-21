import "package:local_store/local_store.dart";
import "package:path_provider/path_provider.dart";
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:learning_core/learning_core.dart';
import 'features/today.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Roboto',
    ], await rootBundle.loadString('assets/fonts/Roboto_LICENSE.txt'));
    yield LicenseEntryWithLineBreaks([
      'Noto Sans Arabic',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  AttemptLog? store;
  try {
    final path = kIsWeb
        ? "lisan"
        : "${(await getApplicationSupportDirectory()).path}/lisan.db";
    store = await openLog(path);
  } catch (_) {
    // Surface storage failures without discarding a database or switching to memory.
  }
  runApp(Lisan(budget: MemoryBudget(), store: store));
}

class Lisan extends StatelessWidget {
  const Lisan({
    super.key,
    required this.budget,
    required this.store,
    this.now = DateTime.now,
  });
  final DateTime Function() now;
  final AttemptLog? store;
  final TimeBudget budget;
  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors =
        ColorScheme.fromSeed(
          seedColor: const Color(0xff006052),
          brightness: brightness,
        ).copyWith(
          surface: dark ? const Color(0xff102720) : const Color(0xfffffaf0),
        );
    return ThemeData(
      colorScheme: colors,
      fontFamily: 'NotoArabic',
      fontFamilyFallback: const ['Roboto'],
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 56),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          side: WidgetStateBorderSide.resolveWith(
            (s) => s.contains(WidgetState.focused)
                ? BorderSide(color: colors.onSurface, width: 3)
                : BorderSide.none,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'لسان',
    debugShowCheckedModeBanner: false,
    locale: const Locale('fa'),
    supportedLocales: const [Locale('fa')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    home: Today(budget: budget, store: store, now: now),
  );
}
