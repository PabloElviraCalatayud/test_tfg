// lib/core/utils/orientation_filters.dart
//
// Filtros de fusión de orientación MARG (acelerómetro + giroscopio +
// magnetómetro), implementados en paralelo para poder compararlos entre
// sí (ver documentacion/especificacion_tecnica_decisiones_diseno.md §7.1):
// no hay gold standard externo disponible para este TFG, así que la
// comparación cruzada Mahony-vs-Madgwick es el método de validación
// disponible para la Opción 1 (solo orientación, sin dead-reckoning de
// posición).
//
// Ambos esperan: giroscopio en rad/s, acelerómetro y magnetómetro en
// cualquier unidad consistente entre llamadas (se normalizan
// internamente, así que da igual si son g/µT o g/Gauss con tal de no
// cambiar de unidad a mitad de sesión). `dt` en segundos, calculado por
// quien llama a partir de timestamps reales de paquete (no un periodo
// nominal fijo: la cola BLE puede descartar paquetes bajo carga, ver §1.1).
//
// El bias de giroscopio NO se corrige aquí dentro: se resta de gx/gy/gz
// ANTES de llamar a update(), mediante el estimador de bias compartido
// (ver stillness_detector.dart) -- así Mahony y Madgwick reciben
// exactamente la misma señal corregida y ninguno de los dos tiene ventaja
// artificial sobre el otro de cara a la comparación.

import 'dart:math' as math;

/// Orientación estimada en radianes (roll = eje X, pitch = eje Y,
/// yaw = eje Z, convención ZYX estándar).
class OrientationEstimate {
  final double roll;
  final double pitch;
  final double yaw;
  const OrientationEstimate(this.roll, this.pitch, this.yaw);
}

/// Base común: estado en cuaternión (q1=w, q2=x, q3=y, q4=z, normalizado)
/// y extracción de Euler, igual para ambos filtros -- solo cambia cómo se
/// calcula la corrección antes de integrar.
abstract class _QuaternionOrientationFilter {
  double q1 = 1.0, q2 = 0.0, q3 = 0.0, q4 = 0.0;

  /// Roll/pitch/yaw en radianes, extraídos del cuaternión actual con las
  /// fórmulas estándar de conversión cuaternión -> Euler (ZYX).
  double get roll => math.atan2(
        2 * (q1 * q2 + q3 * q4),
        1 - 2 * (q2 * q2 + q3 * q3),
      );

  double get pitch {
    final sinp = 2 * (q1 * q3 - q4 * q2);
    if (sinp.abs() >= 1.0) {
      return (sinp.isNegative ? -1.0 : 1.0) * (math.pi / 2);
    }
    return math.asin(sinp);
  }

  double get yaw => math.atan2(
        2 * (q1 * q4 + q2 * q3),
        1 - 2 * (q3 * q3 + q4 * q4),
      );

  OrientationEstimate get estimate => OrientationEstimate(roll, pitch, yaw);

  void reset() {
    q1 = 1.0;
    q2 = 0.0;
    q3 = 0.0;
    q4 = 0.0;
  }

  void _normalizeQuaternion() {
    final norm = math.sqrt(q1 * q1 + q2 * q2 + q3 * q3 + q4 * q4);
    if (norm == 0.0) return;
    q1 /= norm;
    q2 /= norm;
    q3 /= norm;
    q4 /= norm;
  }
}

/// Mahony, Hamel & Pflimlin (2008), "Nonlinear Complementary Filters on
/// the Special Orthogonal Group", IEEE Transactions on Automatic Control,
/// vol. 53, no. 5, pp. 1203-1218. DOI: 10.1109/TAC.2008.923738.
///
/// Filtro complementario no lineal con realimentación PI: el error entre
/// los vectores de referencia medidos (gravedad vía acelerómetro, campo
/// magnético vía magnetómetro) y los predichos por la orientación
/// estimada se calcula como un producto vectorial, y se inyecta sobre la
/// velocidad angular del giroscopio con una ganancia proporcional `kp` y
/// una ganancia integral `ki` que acumula una estimación de bias interna
/// al propio filtro (`_integralFBx/y/z`) -- independiente del estimador de
/// bias compartido externo (ver stillness_detector.dart), que actúa antes,
/// sobre la señal cruda.
class MahonyFilter extends _QuaternionOrientationFilter {
  /// Ganancia proporcional e integral del controlador PI.
  ///
  /// Metodología (ver especificacion_tecnica_decisiones_diseno.md §7.1 y
  /// discusión en chat): se tratan como polos de un sistema de 2º orden,
  /// kp = 2*zeta*omegaN, ki = omegaN^2, con zeta=1 (amortiguamiento
  /// crítico) y omegaN=1.5 rad/s -- valor conservador elegido porque el
  /// sensor va en el pie y sufre picos de aceleración fuertes en cada
  /// impacto de talón, que no queremos que contaminen la corrección.
  /// PLACEHOLDER pendiente de afinar empíricamente con grabaciones reales
  /// (tools/plot_session.py) comparando contra Madgwick.
  final double kp;
  final double ki;

  double _integralFBx = 0.0, _integralFBy = 0.0, _integralFBz = 0.0;

  MahonyFilter({double zeta = 1.0, double omegaN = 1.5})
      : kp = 2.0 * zeta * omegaN,
        ki = omegaN * omegaN;

  @override
  void reset() {
    super.reset();
    _integralFBx = 0.0;
    _integralFBy = 0.0;
    _integralFBz = 0.0;
  }

  /// `gx,gy,gz` en rad/s (ya corregidos de bias externamente),
  /// `ax,ay,az` y `mx,my,mz` en cualquier unidad consistente, `dt` en s.
  void update(
    double gx,
    double gy,
    double gz,
    double ax,
    double ay,
    double az,
    double mx,
    double my,
    double mz,
    double dt,
  ) {
    // Sin acelerómetro no hay referencia de gravedad -- degradar a
    // integración pura del giroscopio en vez de dividir por cero.
    final accelNorm = math.sqrt(ax * ax + ay * ay + az * az);
    final magNorm = math.sqrt(mx * mx + my * my + mz * mz);

    if (accelNorm > 0.0 && magNorm > 0.0) {
      final axN = ax / accelNorm, ayN = ay / accelNorm, azN = az / accelNorm;

      // Campo magnético de referencia: se rota el magnetómetro medido al
      // marco tierra con la orientación actual para aislar su componente
      // horizontal (bx) de la vertical (bz) -- así no hace falta conocer
      // el ángulo de inclinación magnética local, solo el rumbo.
      final mxN = mx / magNorm, myN = my / magNorm, mzN = mz / magNorm;

      final q1q1 = q1 * q1, q1q2 = q1 * q2, q1q3 = q1 * q3, q1q4 = q1 * q4;
      final q2q2 = q2 * q2, q2q3 = q2 * q3, q2q4 = q2 * q4;
      final q3q3 = q3 * q3, q3q4 = q3 * q4;
      final q4q4 = q4 * q4;

      final hx = 2 * (mxN * (0.5 - q3q3 - q4q4) + myN * (q2q3 - q1q4) + mzN * (q2q4 + q1q3));
      final hy = 2 * (mxN * (q2q3 + q1q4) + myN * (0.5 - q2q2 - q4q4) + mzN * (q3q4 - q1q2));
      final hz = 2 * (mxN * (q2q4 - q1q3) + myN * (q3q4 + q1q2) + mzN * (0.5 - q2q2 - q3q3));
      final bx = math.sqrt(hx * hx + hy * hy);
      final bz = hz;

      // Dirección estimada de gravedad (v) y campo magnético (w) bajo la
      // orientación actual.
      final vx = 2 * (q2q4 - q1q3);
      final vy = 2 * (q1q2 + q3q4);
      final vz = q1q1 - q2q2 - q3q3 + q4q4;

      final wx = 2 * bx * (0.5 - q3q3 - q4q4) + 2 * bz * (q2q4 - q1q3);
      final wy = 2 * bx * (q2q3 - q1q4) + 2 * bz * (q1q2 + q3q4);
      final wz = 2 * bx * (q1q3 + q2q4) + 2 * bz * (0.5 - q2q2 - q3q3);

      // Error = producto vectorial entre lo medido y lo predicho, para
      // gravedad y campo magnético a la vez.
      final ex = (ayN * vz - azN * vy) + (myN * wz - mzN * wy);
      final ey = (azN * vx - axN * vz) + (mzN * wx - mxN * wz);
      final ez = (axN * vy - ayN * vx) + (mxN * wy - myN * wx);

      if (ki > 0.0) {
        _integralFBx += ki * ex * dt;
        _integralFBy += ki * ey * dt;
        _integralFBz += ki * ez * dt;
        gx += _integralFBx;
        gy += _integralFBy;
        gz += _integralFBz;
      }

      gx += kp * ex;
      gy += kp * ey;
      gz += kp * ez;
    }

    final halfDt = 0.5 * dt;
    final qa = q1, qb = q2, qc = q3;
    q1 += (-qb * gx - qc * gy - q4 * gz) * halfDt;
    q2 += (qa * gx + qc * gz - q4 * gy) * halfDt;
    q3 += (qa * gy - qb * gz + q4 * gx) * halfDt;
    q4 += (qa * gz + qb * gy - qc * gx) * halfDt;

    _normalizeQuaternion();
  }
}

/// Madgwick, Harrison & Vaidyanathan (2011), "Estimation of IMU and MARG
/// orientation using a gradient descent algorithm", IEEE International
/// Conference on Rehabilitation Robotics (ICORR), Zúrich, pp. 1-7.
/// DOI: 10.1109/ICORR.2011.5975346 (versión revisada por pares; el informe
/// técnico interno de Madgwick (2010, University of Bristol) tiene la
/// derivación algebraica completa y la cifra de coste computacional --
/// 109 operaciones para IMU, 277 para MARG -- pero no pasó revisión por
/// pares, se usa aquí solo como apoyo).
///
/// Plantea la orientación como un problema de optimización: un paso de
/// descenso de gradiente por muestra que minimiza el error entre los
/// vectores de referencia medidos y los predichos por el cuaternión
/// actual, usando un jacobiano analítico exacto y una única ganancia
/// ajustable `beta` -- a diferencia de Mahony, no tiene un acumulador de
/// bias separado en su formulación original.
class MadgwickFilter extends _QuaternionOrientationFilter {
  /// Ganancia única del filtro.
  ///
  /// Fórmula del informe original: beta = sqrt(3/4) * gyroMeasError, con
  /// gyroMeasError = ruido de medida del giroscopo en rad/s. El valor por
  /// defecto (5°/s) es un PLACEHOLDER de orden de magnitud habitual en
  /// implementaciones de referencia -- pendiente de sustituir por una
  /// medida empírica real (desviación típica del giroscopio en reposo,
  /// grabado ~30-60s con el sensor físico quieto, ver
  /// especificacion_tecnica_decisiones_diseno.md §7.1 / discusión en chat).
  final double beta;

  MadgwickFilter({double gyroMeasErrorRadPerSec = 5.0 * math.pi / 180.0})
      : beta = math.sqrt(3.0 / 4.0) * gyroMeasErrorRadPerSec;

  void update(
    double gx,
    double gy,
    double gz,
    double ax,
    double ay,
    double az,
    double mx,
    double my,
    double mz,
    double dt,
  ) {
    // Tasa de cambio del cuaternión a partir solo del giroscopio.
    var qDot1 = 0.5 * (-q2 * gx - q3 * gy - q4 * gz);
    var qDot2 = 0.5 * (q1 * gx + q3 * gz - q4 * gy);
    var qDot3 = 0.5 * (q1 * gy - q2 * gz + q4 * gx);
    var qDot4 = 0.5 * (q1 * gz + q2 * gy - q3 * gx);

    final accelNorm = math.sqrt(ax * ax + ay * ay + az * az);
    final magNorm = math.sqrt(mx * mx + my * my + mz * mz);

    if (accelNorm > 0.0 && magNorm > 0.0) {
      final axN = ax / accelNorm, ayN = ay / accelNorm, azN = az / accelNorm;
      final mxN = mx / magNorm, myN = my / magNorm, mzN = mz / magNorm;

      final _2q1 = 2 * q1, _2q2 = 2 * q2, _2q3 = 2 * q3, _2q4 = 2 * q4;
      final _2q1q3 = 2 * q1 * q3, _2q3q4 = 2 * q3 * q4;
      final q1q1 = q1 * q1, q1q2 = q1 * q2, q1q3 = q1 * q3, q1q4 = q1 * q4;
      final q2q2 = q2 * q2, q2q3 = q2 * q3, q2q4 = q2 * q4;
      final q3q3 = q3 * q3, q3q4 = q3 * q4;
      final q4q4 = q4 * q4;

      // Campo magnético de referencia (igual razonamiento que en Mahony:
      // aislar componente horizontal/vertical rotando el magnetómetro
      // medido al marco tierra con la orientación actual).
      final hx = mxN * q1q1 - _2q1 * myN * q4 + _2q1 * mzN * q3 + mxN * q2q2 +
          _2q2 * myN * q3 + _2q2 * mzN * q4 - mxN * q3q3 - mxN * q4q4;
      final hy = _2q1 * mxN * q4 + myN * q1q1 - _2q1 * mzN * q2 + _2q2 * mxN * q3 -
          myN * q2q2 + myN * q3q3 + _2q3 * mzN * q4 - myN * q4q4;
      final _2bx = math.sqrt(hx * hx + hy * hy);
      final _2bz = -_2q1 * mxN * q3 + _2q1 * myN * q2 + mzN * q1q1 + _2q2 * mxN * q4 -
          mzN * q2q2 + _2q3 * myN * q4 - mzN * q3q3 + mzN * q4q4;
      final _4bx = 2 * _2bx;
      final _4bz = 2 * _2bz;

      // Función objetivo (error entre gravedad/campo medidos y predichos)
      // y su gradiente analítico exacto (jacobiano de Madgwick).
      final s1 = -_2q3 * (2 * q2q4 - _2q1q3 - axN) +
          _2q2 * (2 * q1q2 + _2q3q4 - ayN) -
          _2bz * q3 * (_2bx * (0.5 - q3q3 - q4q4) + _2bz * (q2q4 - q1q3) - mxN) +
          (-_2bx * q4 + _2bz * q2) * (_2bx * (q2q3 - q1q4) + _2bz * (q1q2 + q3q4) - myN) +
          _2bx * q3 * (_2bx * (q1q3 + q2q4) + _2bz * (0.5 - q2q2 - q3q3) - mzN);

      final s2 = _2q4 * (2 * q2q4 - _2q1q3 - axN) +
          _2q1 * (2 * q1q2 + _2q3q4 - ayN) -
          4 * q2 * (1 - 2 * q2q2 - 2 * q3q3 - azN) +
          _2bz * q4 * (_2bx * (0.5 - q3q3 - q4q4) + _2bz * (q2q4 - q1q3) - mxN) +
          (_2bx * q3 + _2bz * q1) * (_2bx * (q2q3 - q1q4) + _2bz * (q1q2 + q3q4) - myN) +
          (_2bx * q4 - _4bz * q2) * (_2bx * (q1q3 + q2q4) + _2bz * (0.5 - q2q2 - q3q3) - mzN);

      final s3 = -_2q1 * (2 * q2q4 - _2q1q3 - axN) +
          _2q4 * (2 * q1q2 + _2q3q4 - ayN) -
          4 * q3 * (1 - 2 * q2q2 - 2 * q3q3 - azN) +
          (-_4bx * q3 - _2bz * q1) * (_2bx * (0.5 - q3q3 - q4q4) + _2bz * (q2q4 - q1q3) - mxN) +
          (_2bx * q2 + _2bz * q4) * (_2bx * (q2q3 - q1q4) + _2bz * (q1q2 + q3q4) - myN) +
          (_2bx * q1 - _4bz * q3) * (_2bx * (q1q3 + q2q4) + _2bz * (0.5 - q2q2 - q3q3) - mzN);

      final s4 = _2q2 * (2 * q2q4 - _2q1q3 - axN) +
          _2q3 * (2 * q1q2 + _2q3q4 - ayN) +
          (-_4bx * q4 + _2bz * q2) * (_2bx * (0.5 - q3q3 - q4q4) + _2bz * (q2q4 - q1q3) - mxN) +
          (-_2bx * q1 + _2bz * q3) * (_2bx * (q2q3 - q1q4) + _2bz * (q1q2 + q3q4) - myN) +
          _2bx * q2 * (_2bx * (q1q3 + q2q4) + _2bz * (0.5 - q2q2 - q3q3) - mzN);

      final gradNorm = math.sqrt(s1 * s1 + s2 * s2 + s3 * s3 + s4 * s4);

      if (gradNorm > 0.0) {
        qDot1 -= beta * (s1 / gradNorm);
        qDot2 -= beta * (s2 / gradNorm);
        qDot3 -= beta * (s3 / gradNorm);
        qDot4 -= beta * (s4 / gradNorm);
      }
    }

    q1 += qDot1 * dt;
    q2 += qDot2 * dt;
    q3 += qDot3 * dt;
    q4 += qDot4 * dt;

    _normalizeQuaternion();
  }
}
