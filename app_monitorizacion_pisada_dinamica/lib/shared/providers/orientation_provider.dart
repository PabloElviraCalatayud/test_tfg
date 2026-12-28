// lib/shared/providers/orientation_provider.dart
//
// Mantiene las instancias "vivas" de los filtros de orientación (ver
// core/utils/orientation_filters.dart) y del detector de inmovilidad (ver
// core/utils/stillness_detector.dart) a lo largo de toda la sesión, y
// expone su salida (roll/pitch/yaw de Madgwick y de Mahony, en radianes)
// para la pantalla de dirección (heading_screen.dart) y para la
// calibración (calibration_screen.dart, que lee el yaw de Madgwick en el
// instante en que termina la calibración como "dirección ideal" fija,
// ver documentacion/especificacion_tecnica_decisiones_diseno.md §7.3).
//
// Deliberadamente separado de sensor_provider.dart / SensorData: ese
// modelo expone roll/pitch/yaw "ingenuos" (atan2 estático del
// acelerómetro/magnetómetro, sin fusión ni integración de giroscopio) que
// ya usan otras pantallas (imu_widget.dart) y el publish MQTT -- no se
// tocan. Este provider es la fusión MARG completa (§7.1), un dato nuevo
// que se añade en paralelo, no un reemplazo.

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/utils/orientation_filters.dart';
import '../../core/utils/stillness_detector.dart';
import 'calibration_provider.dart';

class OrientationState {
  final double madgwickRollRad;
  final double madgwickPitchRad;
  final double madgwickYawRad;
  final double mahonyRollRad;
  final double mahonyPitchRad;
  final double mahonyYawRad;

  const OrientationState({
    this.madgwickRollRad = 0.0,
    this.madgwickPitchRad = 0.0,
    this.madgwickYawRad = 0.0,
    this.mahonyRollRad = 0.0,
    this.mahonyPitchRad = 0.0,
    this.mahonyYawRad = 0.0,
  });
}

class OrientationNotifier extends StateNotifier<OrientationState> {
  final Ref _ref;

  final MadgwickFilter _madgwick = MadgwickFilter();
  final MahonyFilter _mahony = MahonyFilter();
  final StillnessDetector _stillness = StillnessDetector();

  // Tiempo de la última muestra procesada -- se usa un reloj "sintético"
  // (ver processImuSample) para poder calcular dt real entre paquetes
  // tanto en el flujo BLE real (a partir de ts_ms del propio ESP32-S3)
  // como en el modo de datos simulados (a partir de DateTime.now()), sin
  // que el resto de esta clase necesite distinguir entre ambos casos.
  DateTime? _lastSampleTime;

  OrientationNotifier(this._ref) : super(const OrientationState());

  /// Reinicia ambos filtros y el detector de inmovilidad -- llamar al
  /// reconectar por BLE (una reconexión no garantiza continuidad de
  /// orientación: el pie pudo moverse mientras tanto) o al cambiar entre
  /// modo real/datos simulados.
  void reset() {
    _madgwick.reset();
    _mahony.reset();
    _stillness.reset();
    _lastSampleTime = null;
    state = const OrientationState();
  }

  /// Punto de entrada único desde sensor_provider.dart, tanto para el
  /// flujo BLE real como para el modo de datos simulados.
  ///
  /// `gxDps/gyDps/gzDps` en °/s, RAW (sin corregir de bias -- la
  /// corrección se hace aquí dentro, restando el bias vigente en
  /// calibrationProvider). `ax/ay/az` y `mx/my/mz` en cualquier unidad
  /// consistente entre llamadas (los filtros normalizan internamente, ver
  /// orientation_filters.dart) -- m/s² y µT en el flujo BLE real (ver
  /// packet_decoder.dart). `fsr` normalizado 0..1 (12 sensores), para el
  /// detector de inmovilidad. `now` es el instante de la muestra: en BLE
  /// real debe derivarse de ts_ms del propio paquete (no del reloj de la
  /// app, que sufre jitter de la propia transmisión BLE), en modo
  /// simulado basta con DateTime.now().
  void processImuSample({
    required DateTime now,
    required double gxDps,
    required double gyDps,
    required double gzDps,
    required double ax,
    required double ay,
    required double az,
    required double mx,
    required double my,
    required double mz,
    required List<double> fsr,
  }) {
    const degToRad = 3.14159265358979 / 180.0;
    final gxRaw = gxDps * degToRad;
    final gyRaw = gyDps * degToRad;
    final gzRaw = gzDps * degToRad;

    // Detector de inmovilidad automático (§7): si la condición AND se
    // cumple en la ventana actual, reancla el bias compartido. Usa
    // SIEMPRE el giroscopio crudo (sin corregir), igual que
    // stillness_detector.dart espera.
    final biasSample = _stillness.addSample(
      time: now,
      fsr: fsr,
      gx: gxRaw,
      gy: gyRaw,
      gz: gzRaw,
    );
    if (biasSample != null) {
      // Fire-and-forget: persistir en SharedPreferences no debe bloquear
      // el procesado del siguiente paquete IMU (llega a ~120Hz).
      unawaited(_ref.read(calibrationProvider.notifier).updateBiasFromStillness(
            biasSample.gx,
            biasSample.gy,
            biasSample.gz,
          ));
    }

    final bias = _ref.read(calibrationProvider);
    final gx = gxRaw - bias.gyroBiasX;
    final gy = gyRaw - bias.gyroBiasY;
    final gz = gzRaw - bias.gyroBiasZ;

    double dt;
    if (_lastSampleTime == null) {
      dt = 1.0 / 120.0; // primera muestra: periodo nominal del firmware
    } else {
      dt = now.difference(_lastSampleTime!).inMicroseconds / 1e6;
    }
    _lastSampleTime = now;

    // Guarda contra huecos grandes (reconexión BLE, salto de ts_ms) o
    // valores no crecientes (p.ej. tras reset()) -- un dt así de raro
    // desestabilizaría la integración en vez de corregirla.
    if (dt <= 0.0 || dt > 1.0) return;

    _madgwick.update(gx, gy, gz, ax, ay, az, mx, my, mz, dt);
    _mahony.update(gx, gy, gz, ax, ay, az, mx, my, mz, dt);

    state = OrientationState(
      madgwickRollRad: _madgwick.roll,
      madgwickPitchRad: _madgwick.pitch,
      madgwickYawRad: _madgwick.yaw,
      mahonyRollRad: _mahony.roll,
      mahonyPitchRad: _mahony.pitch,
      mahonyYawRad: _mahony.yaw,
    );
  }

  /// Yaw de Madgwick en este instante -- usado por calibration_screen.dart
  /// para fijar la "dirección ideal" (§7.3) en el momento exacto en que
  /// termina la calibración.
  double currentMadgwickYawRad() => _madgwick.yaw;
}

final orientationProvider =
    StateNotifierProvider<OrientationNotifier, OrientationState>(
  (ref) => OrientationNotifier(ref),
);
