// Test unitario de GaitPhaseClassifier -- ver TODO.md ("Sin tests
// automatizados"). No depende de providers ni de plugins nativos: solo
// ejercita la lógica pura de clasificación sobre listas de FSR construidas
// a mano, con la misma indexación de zonas que sensor_data.dart
// (centerOfPressure): dedos+metatarsos [0..6], arco [7,8], talón [9..11].
import 'package:flutter_test/flutter_test.dart';
import 'package:app_monitorizacion_pisada_dinamica/shared/models/gait_phase.dart';

List<double> _fsr({double heel = 0, double fore = 0, double arch = 0}) {
  final v = List<double>.filled(12, 0.0);
  for (final i in [9, 10, 11]) v[i] = heel;
  for (final i in [0, 1, 2, 3, 4, 5, 6]) v[i] = fore;
  for (final i in [7, 8]) v[i] = arch;
  return v;
}

void main() {
  group('GaitPhaseClassifier', () {
    test('fsr vacío -> swing', () {
      expect(GaitPhaseClassifier().classify([]), GaitPhase.swing);
    });

    test('carga nula (reposo) -> swing', () {
      expect(GaitPhaseClassifier().classify(_fsr()), GaitPhase.swing);
    });

    test('talón dominante -> contacto inicial', () {
      expect(
        GaitPhaseClassifier().classify(_fsr(heel: 0.9)),
        GaitPhase.initialContact,
      );
    });

    test('antepié dominante -> despegue (terminal stance)', () {
      expect(
        GaitPhaseClassifier().classify(_fsr(fore: 0.9)),
        GaitPhase.terminalStance,
      );
    });

    test('arco dominante -> apoyo medio', () {
      expect(
        GaitPhaseClassifier().classify(_fsr(arch: 0.9)),
        GaitPhase.midStance,
      );
    });

    test('talón y antepié equilibrados, sin dominancia clara -> apoyo medio',
        () {
      expect(
        GaitPhaseClassifier().classify(_fsr(heel: 0.5, fore: 0.5, arch: 0.3)),
        GaitPhase.midStance,
      );
    });

    test('reset() descarta el pico de referencia acumulado', () {
      // Sin reset: una carga alta (0.9) fija el pico de referencia: una
      // carga mucho menor en la siguiente lectura (0.2) decae por debajo
      // del umbral relativo de oscilación.
      final withoutReset = GaitPhaseClassifier();
      withoutReset.classify(_fsr(heel: 0.9));
      expect(withoutReset.classify(_fsr(heel: 0.2)), GaitPhase.swing);

      // Con reset() de por medio, se compara de nuevo contra el pico por
      // defecto (no contra el 0.9 ya alcanzado) y la misma carga de 0.2
      // ya no cae por debajo del umbral.
      final withReset = GaitPhaseClassifier();
      withReset.classify(_fsr(heel: 0.9));
      withReset.reset();
      expect(withReset.classify(_fsr(heel: 0.2)), GaitPhase.initialContact);
    });
  });

  group('GaitPhaseX', () {
    test('csvCode / fromCsvCode son inversos', () {
      for (final phase in GaitPhase.values) {
        expect(GaitPhaseX.fromCsvCode(phase.csvCode), phase);
      }
    });

    test('código desconocido -> swing por defecto', () {
      expect(GaitPhaseX.fromCsvCode('algo_que_no_existe'), GaitPhase.swing);
    });
  });
}
