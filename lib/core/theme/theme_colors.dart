import 'package:flutter/material.dart';
import '../constants/sensor_thresholds.dart';
import 'app_colors.dart';

class ThemeColors {
  ThemeColors._();

  static Color getColor(
    BuildContext context, {
    required Color darkVariant,
    required Color lightVariant,
  }) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return isDarkMode ? darkVariant : lightVariant;
  }

  static Color getCardBackground(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkCardBackground,
        lightVariant: AppColors.lightCardBackground,
      );

  static Color getCardBackgroundAlt(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkCardBackgroundAlt,
        lightVariant: AppColors.lightCardBackgroundAlt,
      );

  static Color getTextPrimary(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkTextPrimary,
        lightVariant: AppColors.lightTextPrimary,
      );

  static Color getTextSecondary(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkTextSecondary,
        lightVariant: AppColors.lightTextSecondary,
      );

  static Color getTextTertiary(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkTextTertiary,
        lightVariant: AppColors.lightTextTertiary,
      );

  static Color getBorderColor(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkBorderColor,
        lightVariant: AppColors.lightBorderColor,
      );

  static Color getDividerColor(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkDividerColor,
        lightVariant: AppColors.lightDividerColor,
      );

  static Color getPrimary(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkPrimary,
        lightVariant: AppColors.lightPrimary,
      );

  static Color getPrimaryDark(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkPrimaryDark,
        lightVariant: AppColors.lightPrimaryDark,
      );

  static Color getHeaderGradientStart(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkHeaderGradientStart,
        lightVariant: AppColors.lightPrimary,
      );

  static Color getHeaderGradientEnd(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkHeaderGradientEnd,
        lightVariant: AppColors.lightPrimaryDark,
      );

  static Color getNormal(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkNormal,
        lightVariant: AppColors.lightNormal,
      );

  static Color getSuspect(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkSuspect,
        lightVariant: AppColors.lightSuspect,
      );

  static Color getLeakDetected(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkLeakDetected,
        lightVariant: AppColors.lightLeakDetected,
      );

  static Color getStatusColor(BuildContext context, String status) {
    switch (status) {
      case SensorThresholds.statusLeakDetected:
        return getLeakDetected(context);
      case SensorThresholds.statusSuspect:
        return getSuspect(context);
      case SensorThresholds.statusNormal:
      default:
        return getNormal(context);
    }
  }

  static Color getNormalBackground(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkNormalBackground,
        lightVariant: AppColors.lightNormalBackground,
      );

  static Color getSuspectBackground(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkSuspectBackground,
        lightVariant: AppColors.lightSuspectBackground,
      );

  static Color getLeakBackground(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkLeakBackground,
        lightVariant: AppColors.lightLeakBackground,
      );

  static Color getStatusBackground(BuildContext context, String status) {
    switch (status) {
      case SensorThresholds.statusLeakDetected:
        return getLeakBackground(context);
      case SensorThresholds.statusSuspect:
        return getSuspectBackground(context);
      case SensorThresholds.statusNormal:
      default:
        return getNormalBackground(context);
    }
  }

  static Color getFlowColor(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkFlowColor,
        lightVariant: AppColors.lightFlowColor,
      );

  static Color getPressureColor(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkPressureColor,
        lightVariant: AppColors.lightPressureColor,
      );

  static Color getVibrationColor(BuildContext context) => getColor(
        context,
        darkVariant: AppColors.darkVibrationColor,
        lightVariant: AppColors.lightVibrationColor,
      );
}
