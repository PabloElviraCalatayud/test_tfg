// lib/core/theme/app_shad_theme.dart
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'app_colors.dart';

/// ShadColorScheme/ShadThemeData equivalente a AppTheme.dark (Material),
/// reutilizando la misma paleta de AppColors para no perder la identidad
/// visual existente al migrar los widgets a shadcn_ui.
///
/// Los nombres de los campos de ShadColorScheme son los tokens semánticos
/// estándar de shadcn/ui (igual que en la versión web): `accent` NO es el
/// cian de marca (eso es `primary`), sino el tono de highlight/hover
/// sutil -- de ahí que accent/accentForeground se mapeen a bgCardAlt, no a
/// AppColors.accent. success/warning no tienen hueco propio en el esquema
/// base, así que van en `custom` para poder leerlos igual desde los
/// widgets migrados: `ShadTheme.of(context).colorScheme.custom['success']`.
class AppShadTheme {
  static ShadThemeData get dark {
    return ShadThemeData(
      brightness: Brightness.dark,
      radius: const BorderRadius.all(Radius.circular(12)),
      colorScheme: const ShadColorScheme(
        background: AppColors.bgPrimary,
        foreground: AppColors.textPrimary,
        card: AppColors.bgCard,
        cardForeground: AppColors.textPrimary,
        popover: AppColors.bgCardAlt,
        popoverForeground: AppColors.textPrimary,
        primary: AppColors.accent,
        primaryForeground: AppColors.bgPrimary,
        secondary: AppColors.bgCardAlt,
        secondaryForeground: AppColors.textPrimary,
        muted: AppColors.bgSurface,
        mutedForeground: AppColors.textSecondary,
        accent: AppColors.bgCardAlt,
        accentForeground: AppColors.textPrimary,
        destructive: AppColors.danger,
        destructiveForeground: AppColors.textPrimary,
        border: AppColors.divider,
        input: AppColors.divider,
        ring: AppColors.accent,
        selection: Color(0x4D00B4D8), // accent al 30% de opacidad
        custom: {
          'success': AppColors.success,
          'warning': AppColors.warning,
        },
      ),
    );
  }
}
