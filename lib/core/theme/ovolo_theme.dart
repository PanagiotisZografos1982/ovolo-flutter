import 'package:material_ui/material_ui.dart';

import 'ovolo_colors.dart';
import 'ovolo_typography.dart';

final class OvoloTheme {
  OvoloTheme._();

  static ThemeData get light => ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: const ColorScheme.light(
      primary: OvoloColors.primary,
      onPrimary: OvoloColors.onPrimary,
      surface: OvoloColors.surface,
      onSurface: OvoloColors.textPrimary,
      error: OvoloColors.danger,
    ),
    scaffoldBackgroundColor: OvoloColors.background,
    fontFamily: OvoloTypography.body.fontFamily,
    textTheme: const TextTheme(
      headlineMedium: OvoloTypography.title,
      titleLarge: OvoloTypography.heading,
      bodyLarge: OvoloTypography.body,
      bodySmall: OvoloTypography.caption,
    ),
  );
}
