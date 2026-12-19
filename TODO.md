# TODO — mejoras pendientes

Lista de trabajo pendiente sobre la app y las herramientas, para retomar
directamente en la próxima sesión de programación sin tener que redescubrir
qué falta. Ordenada por prioridad dentro de cada bloque.

## Bloqueante: verificar que compila

- [ ] Todo el código de `lib/features/recording/`, `lib/shared/models/gait_phase.dart`,
  `recording_sample.dart`, `recording_session.dart`, `lib/shared/providers/recording_provider.dart`
  y los cambios en `sensor_provider.dart` / `history_service.dart` / `fake_data.dart`
  se escribieron **sin Flutter/Dart SDK disponible** en el entorno de esa sesión.
  Solo se verificó balance de llaves/paréntesis y lectura manual — nunca se
  compiló, analizó (`flutter analyze`) ni ejecutó. Primer paso obligatorio:
  `flutter pub get && flutter analyze && flutter run` y corregir lo que falle.

## Clasificador de fase de marcha (`gait_phase.dart`)

- [x] ~~El `GaitPhaseClassifier` solo compara talón contra antepié/dedos~~ —
  ahora también mira la zona del arco/mediopié (`_archIdx`) y la prioriza
  cuando es la zona dominante, antes de comparar talón-vs-antepié. En la
  demo (`plot_session.py --demo`) `mid_stance` pasó de ser casi invisible a
  un 25% de las muestras, una franja sostenida y visible en
  `ciclo_marcha.png`. Mismo cambio replicado en `tools/plot_session.py`
  (`_classify_phase`) para que sigan contando la misma historia.
- [ ] Validar con datos de un dispositivo real (ahora solo se ha probado
  contra el simulador `GaitWalkSimulator`). El ruido/offset real de los FSR
  puede requerir retocar `_dominanceRatio`, `_swingRatio` o `_minPeak`.
- [x] ~~Sin tests automatizados~~ — añadido
  `test/gait_phase_classifier_test.dart` (lógica pura, sin providers ni
  plugins): cubre las 4 fases, el umbral de oscilación y que `reset()`
  realmente descarta el pico de referencia acumulado.

## Grabación de sesiones

- [x] ~~¿Qué pasa si el BLE se desconecta a mitad de una grabación?~~ —
  `sensor_provider.dart` ahora detecta la transición "conectado → no
  conectado" mientras `isRecording` es true y llama a `stopRecording()`
  automáticamente, para que la sesión no se quede "activa" para siempre.
- [x] ~~No hay aviso en la UI si se exporta una sesión con 0 muestras~~ —
  el botón de exportar de `_SessionTile` (recording_screen.dart) se
  deshabilita y cambia el tooltip cuando `sampleCount == 0`.
- [ ] `getRecordingSamplesRaw` carga todas las muestras de la sesión en
  memoria de golpe. Bien para sesiones cortas; para grabaciones muy largas
  (varios minutos a ~8 Hz o más) considerar export por streaming o un aviso
  de tamaño.
- [ ] No hay límite ni aviso de almacenamiento para grabaciones muy largas en
  SQLite. Añadir un tope razonable o un aviso tipo "sesión larga, puede
  tardar en exportarse".
- [ ] No se puede renombrar una sesión después de grabarla, ni filtrar la
  lista de sesiones por fecha (la pantalla de Historial sí tiene filtros
  temporales). Añadir paridad si merece la pena.

## `tools/plot_session.py`

- [ ] Añadir una gráfica de orientación (roll/pitch/yaw) además de las tres
  actuales (presión, temperatura, ciclo de marcha).
- [ ] Añadir un modo de validación que superponga `step_edge` sobre la
  presión total, para comparar visualmente el detector de pasos ya
  existente (`_detectSteps` en `sensor_provider.dart`) con la fase de marcha
  derivada — útil para justificar en la memoria que son señales
  independientes y coherentes entre sí.
- [ ] Las figuras de ejemplo enviadas (`presion.png`, `temperatura.png`,
  `ciclo_marcha.png`) son con `--demo` (datos sintéticos). Antes de usarlas
  en la memoria final, regenerarlas con una sesión real grabada desde el
  dispositivo.

## Varios

- [ ] El switch "Datos simulados" del Debug se deshabilita durante una
  grabación (`debug_screen.dart`), pero ese flujo nunca se ha probado en un
  dispositivo real, solo leído.
- [ ] Revisar impacto en batería/rendimiento de los inserts en SQLite durante
  grabaciones largas (`appendRecordingSamples` por lotes) — no medido.
- [x] ~~`test/widget_test.dart` roto~~ — era el test de ejemplo de
  `flutter create` (clase `MyApp` + contador), nunca actualizado: fallaba
  siempre porque ni `MyApp` ni el contador existen en `GaitApp`. Sustituido
  por un smoke test real de `GaitPhaseBadge` (sin providers ni plugins).
