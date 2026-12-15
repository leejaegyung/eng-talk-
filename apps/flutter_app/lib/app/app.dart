import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app_language.dart';
import 'l10n/gen/app_localizations.dart';
import 'pasted_callback_prompt.dart';
import 'router.dart';
import 'theme.dart';

class SpeakingCoachApp extends ConsumerWidget {
  const SpeakingCoachApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      locale: ref.watch(appLanguageProvider).value,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) =>
          PastedCallbackPrompt(child: child ?? const SizedBox.shrink()),
    );
  }
}
