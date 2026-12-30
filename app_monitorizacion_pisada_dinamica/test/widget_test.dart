// Este era el test de ejemplo que genera `flutter create` (una app
// contador con una clase `MyApp`); nunca se actualizó al construir GaitApp
// y llevaba tiempo roto (`MyApp` no existe, ni hay ningún contador).
//
// Se sustituye por un smoke test real de GaitPhaseBadge: un widget propio
// de la app, sin depender de providers ni de plugins nativos (BLE/sqflite/
// MQTT), que no están mockeados en este entorno de test.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_monitorizacion_pisada_dinamica/features/recording/presentation/widgets/gait_phase_badge.dart';
import 'package:app_monitorizacion_pisada_dinamica/shared/models/gait_phase.dart';

void main() {
  testWidgets('GaitPhaseBadge muestra la etiqueta de la fase', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GaitPhaseBadge(phase: GaitPhase.midStance),
        ),
      ),
    );

    expect(find.text('Apoyo medio'), findsOneWidget);
  });

  testWidgets('GaitPhaseBadge grande sigue mostrando la misma etiqueta',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GaitPhaseBadge(phase: GaitPhase.swing, large: true),
        ),
      ),
    );

    expect(find.text('Oscilación'), findsOneWidget);
  });
}
