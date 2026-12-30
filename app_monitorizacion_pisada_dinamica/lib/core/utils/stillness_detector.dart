// lib/core/utils/stillness_detector.dart
//
// Detector de inmovilidad del pie, condición AND (ver
// documentacion/especificacion_tecnica_decisiones_diseno.md §7):
//   1. FSR: varios sensores distribuidos por el pie (no solo talón o solo
//      punta) por encima de un umbral de contacto, sostenido durante toda
//      la ventana (no un único paquete instantáneo).
//   2. IMU: el giroscopio se mantiene casi constante (energía de velocidad
//      angular baja, estilo "Angular Rate Energy" de Skog, Handel,
//      Nilsson & Rantakokko, 2010, "Zero-Velocity Detection—An Algorithm
//      Evaluation", IEEE Trans. Biomedical Engineering) durante toda la
//      ventana de 750ms.
// Combinación AND, no OR: un patrón de pisada plana puede activar todos
// los FSR a la vez sin que el usuario esté parado, y ahí el giroscopio
// sigue mostrando el movimiento real de la marcha -- se exige que ambas
// señales coincidan.
//
// Cuando se confirma inmovilidad, expone la media del giroscopio (RAW,
// sin corregir de bias) durante la ventana como nueva estimación de bias
// -- en reposo real, cualquier lectura de velocidad angular no nula es
// bias puro, no movimiento. Es un detector CONTINUO (corre todo el rato
// durante la marcha normal, reancla el bias cuando detecta una pausa),
// distinto del flujo de calibración inicial guiado por UI (ver
// calibration_screen.dart), que es un promedio directo durante una
// quietud forzada explícita, no esta condición AND automática.

class GyroBiasSample {
  final double gx, gy, gz; // rad/s, media sobre la ventana
  const GyroBiasSample(this.gx, this.gy, this.gz);
}

class _Sample {
  final DateTime time;
  final List<double> fsr;
  final double gx, gy, gz;
  const _Sample(this.time, this.fsr, this.gx, this.gy, this.gz);
}

class StillnessDetector {
  /// Ventana de evaluación -- 750ms, punto medio del rango 500ms-1s que
  /// el autor confirmó como "más que suficiente" (§7, punto C DECIDIDO).
  static const Duration windowDuration = Duration(milliseconds: 750);

  /// FSR normalizado (0..1, fondo de escala 10kg -- ver
  /// SensorCalibration.kFsrPressureMaxG) por encima del cual se considera
  /// que ESE sensor concreto está en contacto. PLACEHOLDER pendiente de
  /// afinar con datos reales (tools/plot_session.py): ~500g.
  static const double fsrContactThreshold = 0.05;

  /// Cuántos de los 12 FSR deben estar en contacto a la vez para contar
  /// como "varios sensores distribuidos", no solo talón o solo punta.
  /// PLACEHOLDER.
  static const int minContactSensors = 4;

  /// Umbral de "energía" de velocidad angular (rad/s)² -- media de
  /// (gx²+gy²+gz²) sobre la ventana. Por debajo de esto se considera que
  /// el giroscopio está "casi constante". PLACEHOLDER: ~3°/s de margen,
  /// convertido a rad/s y elevado al cuadrado.
  static const double _gyroQuietThresholdDegPerSec = 3.0;
  static const double gyroEnergyThreshold =
      _gyroQuietThresholdDegPerSec * _gyroQuietThresholdDegPerSec * (3.14159265358979 / 180.0) * (3.14159265358979 / 180.0);

  final List<_Sample> _buffer = [];

  /// Añade una muestra fresca de IMU+FSR. `gx/gy/gz` en rad/s, SIN
  /// corregir de bias (es precisamente lo que este detector estima).
  /// Devuelve una nueva estimación de bias si la condición AND se cumple
  /// en toda la ventana actual, o null si no.
  GyroBiasSample? addSample({
    required DateTime time,
    required List<double> fsr,
    required double gx,
    required double gy,
    required double gz,
  }) {
    _buffer.add(_Sample(time, fsr, gx, gy, gz));

    final cutoff = time.subtract(windowDuration);
    _buffer.removeWhere((s) => s.time.isBefore(cutoff));

    // Ventana todavía no llena (p.ej. justo tras conectar) -- no evaluar.
    if (_buffer.isEmpty || time.difference(_buffer.first.time) < windowDuration) {
      return null;
    }

    for (final s in _buffer) {
      final contactCount = s.fsr.where((v) => v >= fsrContactThreshold).length;
      if (contactCount < minContactSensors) {
        return null; // condición FSR rota en algún punto de la ventana
      }
    }

    double sumGx = 0, sumGy = 0, sumGz = 0, sumEnergy = 0;
    for (final s in _buffer) {
      sumGx += s.gx;
      sumGy += s.gy;
      sumGz += s.gz;
      sumEnergy += s.gx * s.gx + s.gy * s.gy + s.gz * s.gz;
    }
    final n = _buffer.length;
    final avgEnergy = sumEnergy / n;

    if (avgEnergy > gyroEnergyThreshold) {
      return null; // condición giroscopio rota: sigue habiendo movimiento real
    }

    return GyroBiasSample(sumGx / n, sumGy / n, sumGz / n);
  }

  void reset() => _buffer.clear();
}
