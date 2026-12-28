// lib/shared/providers/calibration_provider.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/calibration_profile.dart';

// ── Keys ──────────────────────────────────────────────────────────────────
const _kCalibrated     = 'calibration_done';
const _kGyroBiasX      = 'calibration_gyro_bias_x';
const _kGyroBiasY      = 'calibration_gyro_bias_y';
const _kGyroBiasZ      = 'calibration_gyro_bias_z';
const _kReferenceYaw   = 'calibration_reference_yaw';

class CalibrationNotifier extends StateNotifier<CalibrationProfile> {
  CalibrationNotifier() : super(const CalibrationProfile()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = CalibrationProfile(
      calibrated: prefs.getBool(_kCalibrated) ?? false,
      gyroBiasX: prefs.getDouble(_kGyroBiasX) ?? 0.0,
      gyroBiasY: prefs.getDouble(_kGyroBiasY) ?? 0.0,
      gyroBiasZ: prefs.getDouble(_kGyroBiasZ) ?? 0.0,
      referenceYawRad: prefs.getDouble(_kReferenceYaw) ?? 0.0,
    );
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kCalibrated, state.calibrated);
    await prefs.setDouble(_kGyroBiasX, state.gyroBiasX);
    await prefs.setDouble(_kGyroBiasY, state.gyroBiasY);
    await prefs.setDouble(_kGyroBiasZ, state.gyroBiasZ);
    await prefs.setDouble(_kReferenceYaw, state.referenceYawRad);
  }

  /// Guarda el resultado completo de una calibración (bias medido +
  /// dirección ideal fijada, ver calibration_screen.dart) y la marca
  /// como hecha.
  Future<void> saveCalibration({
    required double gyroBiasX,
    required double gyroBiasY,
    required double gyroBiasZ,
    required double referenceYawRad,
  }) async {
    state = state.copyWith(
      calibrated: true,
      gyroBiasX: gyroBiasX,
      gyroBiasY: gyroBiasY,
      gyroBiasZ: gyroBiasZ,
      referenceYawRad: referenceYawRad,
    );
    await _save();
  }

  DateTime? _lastStillnessPersist;

  /// Reanclaje continuo del bias por el detector de inmovilidad
  /// automático (§7, distinto de la calibración inicial guiada) -- no
  /// toca `referenceYawRad` ni el flag `calibrated`, solo refina el bias.
  ///
  /// El detector puede disparar en cada muestra IMU mientras el pie siga
  /// quieto (potencialmente decenas de veces por segundo) -- el estado en
  /// memoria se actualiza siempre (para que la corrección de bias en
  /// orientation_provider.dart use el valor más reciente), pero la
  /// escritura a SharedPreferences se limita a como mucho una vez por
  /// segundo: sin esto, cualquier pausa prolongada de pie generaría
  /// escrituras a disco continuas sin ningún beneficio real.
  Future<void> updateBiasFromStillness(double gx, double gy, double gz) async {
    state = state.copyWith(gyroBiasX: gx, gyroBiasY: gy, gyroBiasZ: gz);

    final now = DateTime.now();
    if (_lastStillnessPersist != null &&
        now.difference(_lastStillnessPersist!) < const Duration(seconds: 1)) {
      return;
    }
    _lastStillnessPersist = now;
    await _save();
  }
}

final calibrationProvider =
    StateNotifierProvider<CalibrationNotifier, CalibrationProfile>(
  (ref) => CalibrationNotifier(),
);
