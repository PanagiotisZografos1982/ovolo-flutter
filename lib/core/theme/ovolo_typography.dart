import 'package:flutter/painting.dart';

import 'ovolo_colors.dart';

final class OvoloTypography {
  OvoloTypography._();

  static const TextStyle title = TextStyle(
    fontFamily: 'Inter',
    fontSize: 28,
    height: 36 / 28,
    fontWeight: FontWeight.w700,
    color: OvoloColors.textPrimary,
  );

  static const TextStyle heading = TextStyle(
    fontFamily: 'Inter',
    fontSize: 20,
    height: 28 / 20,
    fontWeight: FontWeight.w600,
    color: OvoloColors.textPrimary,
  );

  static const TextStyle body = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w400,
    color: OvoloColors.textPrimary,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w400,
    color: OvoloColors.textPrimary,
  );
}
