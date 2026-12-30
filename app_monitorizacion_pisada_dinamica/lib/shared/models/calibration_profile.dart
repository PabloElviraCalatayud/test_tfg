// lib/shared/models/calibration_profile.dart
//
// Resultado de la calibración inicial de bias de giroscopio (ver
// documentacion/especificacion_tecnica_decisiones_diseno.md §7.2).
// Decisión del autor: se guarda en la app (no en la NVS del ESP32-S3) --
// más simple, a cambio de perderse si se reinstala la app o se cambia de
// móvil.

class CalibrationProfile {
  final bool calibrated;
  final double gyroBiasX; // rad/s
  final double gyroBiasY; // rad/s
  final double gyroBiasZ; // rad/s

  /// Yaw de Madgwick capturado en el instante en que terminó la
  /// calibración -- la "dirección ideal" fija de §7.3, nunca se
  /// re-ancla sola durante una sesión.
  final double referenceYawRad;

  const CalibrationProfile({
    this.calibrated = false,
    this.gyroBiasX = 0.0,
    this.gyroBiasY = 0.0,
    this.gyroBiasZ = 0.0,
    this.referenceYawRad = 0.0,
  });

  CalibrationProfile copyWith({
    bool? calibrated,
    double? gyroBiasX,
    double? gyroBiasY,
    double? gyroBiasZ,
    double? referenceYawRad,
  }) {
    return CalibrationProfile(
      calibrated: calibrated ?? this.calibrated,
      gyroBiasX: gyroBiasX ?? this.gyroBiasX,
      gyroBiasY: gyroBiasY ?? this.gyroBiasY,
      gyroBiasZ: gyroBiasZ ?? this.gyroBiasZ,
      referenceYawRad: referenceYawRad ?? this.referenceYawRad,
    );
  }
}
