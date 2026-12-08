import 'package:flutter/material.dart';
import 'theme_colors.dart';

/// Corner radii. Three sizes only: inline chips and icons, controls, cards.
class AppRadius {
  AppRadius._();
  static const double small = 8;
  static const double medium = 12;
  static const double large = 16;

  static BorderRadius get smallAll => BorderRadius.circular(small);
  static BorderRadius get mediumAll => BorderRadius.circular(medium);
  static BorderRadius get largeAll => BorderRadius.circular(large);
}

/// The app's text scale. Widgets use these instead of one-off sizes so the
/// same kind of text looks the same on every screen.
class AppText {
  AppText._();

  /// Page or screen title (in headers).
  static const TextStyle pageTitle = TextStyle(
    fontFamily: 'Poppins',
    fontSize: 22,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
  );

  /// Section title inside a page.
  static TextStyle sectionTitle(BuildContext context) => TextStyle(
    fontFamily: 'Poppins',
    fontSize: 16,
    height: 1.4,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    color: ThemeColors.getTextPrimary(context),
  );

  /// Title of a card or list row.
  static TextStyle cardTitle(BuildContext context, {Color? color}) => TextStyle(
    fontSize: 15,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: color ?? ThemeColors.getTextPrimary(context),
  );

  /// Running text.
  static TextStyle body(BuildContext context, {Color? color}) => TextStyle(
    fontSize: 14,
    height: 1.5,
    color: color ?? ThemeColors.getTextPrimary(context),
  );

  /// Secondary text under a title.
  static TextStyle secondary(BuildContext context) => TextStyle(
    fontSize: 13,
    height: 1.45,
    color: ThemeColors.getTextSecondary(context),
  );

  /// Small labels and timestamps. The smallest size in the app.
  static TextStyle caption(BuildContext context, {Color? color}) => TextStyle(
    fontSize: 12,
    height: 1.4,
    color: color ?? ThemeColors.getTextSecondary(context),
  );

  /// A short label above a value (sentence case, not spaced capitals).
  static TextStyle label(BuildContext context, {Color? color}) => TextStyle(
    fontSize: 12,
    height: 1.4,
    fontWeight: FontWeight.w500,
    color: color ?? ThemeColors.getTextSecondary(context),
  );
}
