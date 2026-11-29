import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../core/core.dart';
import '../ui/edifier_studio_shell.dart';

/// Signature for an optional custom top-level UI shell override (useful in tests).
typedef StudioShellBuilder = Widget Function(
  BuildContext context,
  AppController controller,
);

/// Root widget configuring [ShadApp], Dark/Light studio themes, bundled Google Fonts,
/// zh-CN/en-US localization, and mounting the main desktop shell.
class TimbreApp extends StatelessWidget {
  const TimbreApp({
    super.key,
    required this.controller,
    this.shellBuilder,
  });

  final AppController controller;
  final StudioShellBuilder? shellBuilder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final settings = controller.settings;
        return ShadApp(
          title: AppMetadata.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: settings.themePreference.themeMode,
          locale: settings.localePreference.locale,
          supportedLocales: const <Locale>[
            Locale('zh', 'CN'),
            Locale('en', 'US'),
          ],
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          materialThemeBuilder: (context, theme) {
            final isDark = theme.brightness == Brightness.dark;
            return theme.copyWith(
              textTheme: theme.textTheme.apply(
                fontFamily: StudioTypography.sansFamily,
                fontFamilyFallback: StudioTypography.sansFallback,
              ),
              primaryTextTheme: theme.primaryTextTheme.apply(
                fontFamily: StudioTypography.sansFamily,
                fontFamilyFallback: StudioTypography.sansFallback,
              ),
              extensions: <ThemeExtension<dynamic>>[
                isDark ? StudioThemeTokens.dark : StudioThemeTokens.light,
              ],
            );
          },
          home: Builder(
            builder: (shellContext) {
              final child = shellBuilder != null
                  ? shellBuilder!(shellContext, controller)
                  : EdifierStudioShell(controller: controller);
              return DefaultTextStyle.merge(
                style: StudioTypography.sans(),
                child: child,
              );
            },
          ),
        );
      },
    );
  }
}
