// lib/features/heading/presentation/screens/heading_screen.dart
//
// Pantalla de "dirección de pisada" (ver documentacion/
// especificacion_tecnica_decisiones_diseno.md §7.3): una línea fija que
// marca la dirección ideal (la que tenía el pie al terminar la
// calibración, ver calibration_screen.dart) y una flecha que gira en
// vivo mostrando cuánto se ha desviado de esa dirección. Solo usa
// Madgwick (el filtro de producción, §7.1) -- Mahony corre en paralelo
// únicamente para la comparación de la memoria, nunca para pilotar esta
// pantalla.

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/providers/orientation_provider.dart';
import '../../../../shared/providers/calibration_provider.dart';

/// Normaliza un ángulo en radianes al rango (-pi, pi].
double _wrapAngle(double a) {
  final twoPi = 2 * math.pi;
  a = a % twoPi;
  if (a > math.pi) a -= twoPi;
  if (a < -math.pi) a += twoPi;
  return a;
}

class HeadingScreen extends ConsumerWidget {
  const HeadingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orientation = ref.watch(orientationProvider);
    final calibration = ref.watch(calibrationProvider);

    final deviationRad =
        _wrapAngle(orientation.madgwickYawRad - calibration.referenceYawRad);
    final deviationDeg = deviationRad * 180.0 / math.pi;

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      appBar: AppBar(
        title: const Text('Dirección de pisada'),
        backgroundColor: AppColors.bgPrimary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              if (!calibration.calibrated) ...[
                _NotCalibratedBanner(
                  onCalibrate: () => context.push('/calibration'),
                ),
                const SizedBox(height: 16),
              ],
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(
                      painter: _HeadingPainter(deviationRad: deviationRad),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _DeviationReadout(deviationDeg: deviationDeg),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotCalibratedBanner extends StatelessWidget {
  final VoidCallback onCalibrate;
  const _NotCalibratedBanner({required this.onCalibrate});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.warning.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.warning.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_outlined, color: AppColors.warning, size: 16),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Todavía no has calibrado: la dirección ideal es provisional (0°).',
                style: TextStyle(color: AppColors.warning, fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: onCalibrate,
              child: const Text('Calibrar', style: TextStyle(color: AppColors.warning)),
            ),
          ],
        ),
      );
}

class _DeviationReadout extends StatelessWidget {
  final double deviationDeg;
  const _DeviationReadout({required this.deviationDeg});

  /// Margen por debajo del cual se considera "alineado", no una desviación
  /// real -- cualquier filtro de orientación tiene algo de ruido/deriva
  /// residual incluso con el pie quieto. PLACEHOLDER pendiente de afinar
  /// con datos reales.
  static const double _alignedThresholdDeg = 5.0;

  @override
  Widget build(BuildContext context) {
    final abs = deviationDeg.abs();
    final aligned = abs < _alignedThresholdDeg;
    final color = aligned
        ? AppColors.success
        : (abs < 20.0 ? AppColors.warning : AppColors.danger);

    final String label;
    if (aligned) {
      label = 'ALINEADO';
    } else {
      final side = deviationDeg > 0 ? 'DERECHA' : 'IZQUIERDA';
      label = 'DESVIADO ${abs.toStringAsFixed(0)}° A LA $side';
    }

    return Column(
      children: [
        Text(
          label,
          style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          '${deviationDeg.toStringAsFixed(1)}° respecto a la dirección ideal',
          style: const TextStyle(color: AppColors.textDisabled, fontSize: 12),
        ),
      ],
    );
  }
}

/// Dibuja la referencia fija (siempre apuntando hacia arriba en pantalla
/// -- por definición, "la dirección ideal" es la que el usuario tenía al
/// terminar de calibrar) y la flecha en vivo, rotada por la desviación
/// actual respecto a esa referencia.
///
/// Convenio de signo: se asume que un yaw creciente de Madgwick gira la
/// flecha en sentido horario en pantalla. Es una elección cosmética sin
/// implicaciones en el resto del diseño -- si en pruebas con hardware
/// real resulta invertida (según cómo quede montado el sensor en la
/// plantilla), basta con negar `deviationRad` aquí.
class _HeadingPainter extends CustomPainter {
  final double deviationRad;
  const _HeadingPainter({required this.deviationRad});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(size.width, size.height) / 2 - 8;

    // Círculo de fondo
    canvas.drawCircle(
      Offset(cx, cy),
      r,
      Paint()..color = AppColors.bgCard,
    );
    canvas.drawCircle(
      Offset(cx, cy),
      r,
      Paint()
        ..color = AppColors.divider
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Referencia fija: "dirección ideal", siempre hacia arriba
    final refPaint = Paint()
      ..color = AppColors.textDisabled
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx, cy - r + 4), Offset(cx, cy - r * 0.55), refPaint);

    // Flecha en vivo, rotada por la desviación actual
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(deviationRad);

    final abs = deviationRad.abs() * 180.0 / math.pi;
    final arrowColor = abs < 5.0
        ? AppColors.success
        : (abs < 20.0 ? AppColors.warning : AppColors.danger);

    final arrowPaint = Paint()
      ..color = arrowColor
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(0, -r * 0.85)
      ..lineTo(-r * 0.18, -r * 0.5)
      ..lineTo(-r * 0.07, -r * 0.5)
      ..lineTo(-r * 0.07, r * 0.55)
      ..lineTo(r * 0.07, r * 0.55)
      ..lineTo(r * 0.07, -r * 0.5)
      ..lineTo(r * 0.18, -r * 0.5)
      ..close();
    canvas.drawPath(path, arrowPaint);

    canvas.restore();

    // Centro
    canvas.drawCircle(Offset(cx, cy), 4, Paint()..color = AppColors.textPrimary);
  }

  @override
  bool shouldRepaint(_HeadingPainter old) => old.deviationRad != deviationRad;
}
