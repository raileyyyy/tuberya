import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

/// Shared border radius/appearance for [LabeledTextField] and any other
/// field styled to match it (e.g. the role dropdown on the registration
/// screen) — flat filled, no visible stroke at rest.
const kFieldRadius = 16.0;

OutlineInputBorder fieldBorder() {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(kFieldRadius),
    borderSide: BorderSide.none,
  );
}

OutlineInputBorder fieldFocusedBorder(BuildContext context) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(kFieldRadius),
    borderSide: BorderSide(color: ThemeColors.getPrimary(context), width: 1.5),
  );
}

/// A form field with its label rendered above the input (per the auth
/// screens' Figma spec) instead of Material's default floating labelText.
class LabeledTextField extends StatelessWidget {
  const LabeledTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hintText,
    this.icon,
    this.obscureText = false,
    this.suffixIcon,
    this.keyboardType,
    this.validator,
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final String? hintText;
  final IconData? icon;
  final bool obscureText;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          obscureText: obscureText,
          keyboardType: keyboardType,
          validator: validator,
          enabled: enabled,
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: icon != null ? Icon(icon) : null,
            suffixIcon: suffixIcon,
            border: fieldBorder(),
            enabledBorder: fieldBorder(),
            focusedBorder: fieldFocusedBorder(context),
          ),
        ),
      ],
    );
  }
}
