import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/sensor_data.dart';
import '../models/mqtt_message.dart';
import '../models/gait_phase.dart';
import '../models/recording_sample.dart';
import '../../core/utils/fake_data.dart';
import '../../core/utils/packet_decoder.dart';
import '../../core/services/ble_service.dart';
import 'device_provider.dart';
import '../../core/services/mqtt_service.dart';
import 'history_provider.dart';
import 'recording_provider.dart';
import 'orientation_provider.dart';

final useFakeDataProvider = StateProvider<bool>((ref) => true);
final _extraStepsProvider = StateProvider<int>((ref) => 0);
final stepGoalProvider = StateProvider<int>((ref) => FakeData.stepGoal);

final sensorDataProvider =
StateNotifierProvider<SensorDataNotifier, SensorData>((ref) {
  return SensorDataNotifier(ref);
});

class SensorDataNotifier extends StateNotifier<SensorData>
    with WidgetsBindingObserver {
  final Ref _ref;
  Timer? _fakeTimer;
  StreamSubscription? _bleSub;
  StreamSubscription? _bleConnStateSub;
  DateTime? _lastFakeTick;

  // ─────────────────────────────────────────────────────────
  // FASE DE MARCHA + GRABACIÓN DE SESIONES
  // ─────────────────────────────────────────────────────────
  final GaitPhaseClassifier _phaseClassifier = GaitPhaseClassifier();
  GaitPhase _lastPhase = GaitPhase.swing;

  int? _recordingSessionId;
  DateTime? _recordingStartedAt;
  final List<RecordingSample> _recordingBuffer = [];
  Timer? _recordingFlushTimer;

  // ─────────────────────────────────────────────────────────
  // DETECCIÓN DE PASOS (datos BLE reales)
  // ─────────────────────────────────────────────────────────
  // El firmware no calcula pasos (packet_decoder siempre manda
  // stepCount=0): se detectan aquí sobre el pico de presión de los 12
  // FSR (valores normalizados 0..1). Se usa el máximo (no la media)
  // para que un único sensor presionado —como al probar pulsando los
  // FSR con la mano— ya cuente como paso.
  //
  // Un umbral ABSOLUTO (p.ej. "cuenta si peak >= 0.15") asume que "sin
  // presión" lee cerca de 0. En la práctica el reposo de este hardware
  // se ha visto asentado en ~0.17 (precarga mecánica del sensor/insuela)
  // y ahí se queda siempre por encima de cualquier umbral razonable: se
  // arma una vez al conectar y ya no vuelve a bajar nunca -> nunca vuelve
  // a contar. Por eso se detecta la SUBIDA relativa (delta entre paquetes
  // consecutivos) en vez del nivel absoluto: da igual en que nivel esté
  // el reposo, un paso siempre implica un salto hacia arriba seguido, mas
  // tarde, de uno hacia abajo.
  static const double _stepRiseThreshold = 0.01; // ~1000 g de subida entre paquetes

  double? _lastPeak; // null = aun no se ha fijado la base tras (re)conectar
  int _stepCount = 0;
  bool _stepArmed = true;

  int _detectSteps(List<double> fsr, List<double> temperature) {
    if (fsr.isEmpty) {
      debugPrint('[STEPS] fsr vacio, no se puede detectar nada');
      return _stepCount;
    }

    final peak = fsr.reduce((a, b) => a > b ? a : b);

    if (_lastPeak == null) {
      // Primera lectura tras (re)conectar: solo fija la base (sea cual
      // sea el reposo real), no cuenta como paso.
      _lastPeak = peak;
      debugPrint('[STEPS] base inicial fijada en peak=${peak.toStringAsFixed(4)}');
      return _stepCount;
    }

    final delta = peak - _lastPeak!;
    _lastPeak = peak;

    if (_stepArmed && delta >= _stepRiseThreshold) {
      _stepCount++;
      _stepArmed = false;
      debugPrint('[STEPS] ¡PASO! peak=${peak.toStringAsFixed(4)} '
          'delta=${delta.toStringAsFixed(4)} -> total=$_stepCount');

      // Fire-and-forget: no bloquea el procesado del siguiente paquete BLE.
      // Solo pasos reales (datos BLE) se persisten -- _fakeTick() nunca
      // llama a _detectSteps, asi que el modo demo no contamina el historial.
      final history = _ref.read(historyServiceProvider);
      history.incrementToday(1).catchError((e) {
        debugPrint('[STEPS] Error guardando en el historial: $e');
      });
      // Trazabilidad: guarda con que reparto de FSR/temperatura se dio
      // exactamente este paso, para poder consultarlo despues en el
      // historial (ver dayStepEventsProvider).
      history.recordStepEvent(fsr: fsr, temperature: temperature).catchError((e) {
        debugPrint('[STEPS] Error guardando evento de paso: $e');
      });
      // Refresca el Historial en vivo si el usuario lo tiene abierto
      // mientras camina -- si no, es un invalidate barato que no hace nada.
      invalidateHistory(_ref.invalidate);
    } else if (!_stepArmed && delta <= -_stepRiseThreshold) {
      _stepArmed = true;
      debugPrint('[STEPS] rearmado peak=${peak.toStringAsFixed(4)} '
          'delta=${delta.toStringAsFixed(4)}');
    }

    return _stepCount;
  }

  SensorDataNotifier(this._ref)
      : super(SensorData.fromSnapshot(FakeData.generateRandom())) {
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_init);
  }

  Future<void> _init() async {
    if (!mounted) return;

    // Siembra el contador en memoria con lo ya guardado hoy, para que un
    // relanzamiento de la app el mismo dia no muestre el contador a 0
    // mientras llega el primer paquete BLE.
    try {
      _stepCount = await _ref.read(historyServiceProvider).getTodaySteps();
    } catch (e) {
      debugPrint('[STEPS] Error leyendo historial de hoy: $e');
    }

    if (!mounted) return;

    // El MQTT es independiente de si hay un ESP32-S3 conectado por BLE o
    // no: se conecta una vez al arrancar la app y se queda intentando
    // reconectar solo (ver MqttService._scheduleReconnect). Antes solo se
    // conectaba dentro de DeviceNotifier.connectTo(), tras un emparejamiento
    // BLE real -- por eso en modo "datos simulados" nunca se publicaba nada.
    _ref.read(mqttServiceProvider).connect('mqtt_web_client').catchError((e) {
      debugPrint('[MQTT] Error al conectar: $e');
    });

    _ref.listen<bool>(useFakeDataProvider, (_, useFake) {
      _restartFlow();
    });

    _restartFlow();
  }

  // ─────────────────────────────────────────────────────────
  // LIFECYCLE
  // ─────────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onResume();
    }
  }

  void _onResume() {
    _restartFlow();
  }

  void _restartFlow() {
    _stopAll();

    final useFake = _ref.read(useFakeDataProvider);
    debugPrint('[STEPS] _restartFlow useFakeData=$useFake');

    // Cambiar de fuente de datos (real <-> simulada) es una discontinuidad
    // real de orientación -- igual que una reconexión BLE nueva (ver
    // _startBleListener), reempezar los filtros desde cero.
    _ref.read(orientationProvider.notifier).reset();

    if (useFake) {
      _startFakeTimer();
    } else {
      _startBleListener();
      state = SensorData.fromSnapshot(FakeData.zero());
    }
  }

  // ─────────────────────────────────────────────────────────
  // MQTT
  // ─────────────────────────────────────────────────────────

  void _publish(MqttMessage msg) {
    final mqtt = _ref.read(mqttServiceProvider);
    if (!mqtt.isConnected) return;

    mqtt.publish(msg.topic, msg.toJson());
  }

  void _publishAll(SensorData data) {
    // Datos simulados -> topic "test" fijo, para poder probar el pipeline
    // MQTT/backend sin tener el ESP32-S3 conectado. Datos reales -> el id
    // (MAC) del dispositivo BLE conectado.
    final useFake = _ref.read(useFakeDataProvider);
    final rawDeviceId =
        useFake ? "test" : (_ref.read(deviceProvider).deviceId ?? "unknown");
    final topicDeviceId = rawDeviceId.replaceAll(':', '');

    _publish(
      MqttMessage(
        topic: "flutter_pisada/$topicDeviceId/telemetry",
        deviceId: rawDeviceId,
        timestamp: DateTime.now(),
        data: {
          "fsr": data.fsr,
          "temperature": data.temperature,

          "acc_x": data.accX,
          "acc_y": data.accY,
          "acc_z": data.accZ,

          "gyro_x": data.gyroX,
          "gyro_y": data.gyroY,
          "gyro_z": data.gyroZ,

          "mag_x": data.magX,
          "mag_y": data.magY,
          "mag_z": data.magZ,

          "roll": data.roll,
          "pitch": data.pitch,
          "yaw": data.yaw,

          "step_count": data.stepCount,
          "step_goal": data.stepGoal,
        },
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // FAKE DATA
  // ─────────────────────────────────────────────────────────

  // Cadencia del modo simulado: suficientemente rápida (unos 8 Hz) para que
  // se pueda apreciar la forma del ciclo de marcha en el gráfico en vivo y
  // en una grabación de ejemplo, sin acercarse a la carga de un flujo BLE
  // real (~30-50 Hz). Antes era un tick por segundo, demasiado espaciado
  // para mostrar nada parecido a una zancada (dura ~1 s entera).
  static const Duration _fakeTickInterval = Duration(milliseconds: 120);

  void _startFakeTimer() {
    _fakeTimer?.cancel();
    _lastFakeTick = null;
    _phaseClassifier.reset();
    _lastPhase = GaitPhase.swing;
    _fakeTimer = Timer.periodic(_fakeTickInterval, (_) => _fakeTick());
    _fakeTick();
  }

  void _fakeTick() {
    if (!mounted) return;

    final now = DateTime.now();
    final dt = _lastFakeTick == null
        ? _fakeTickInterval
        : now.difference(_lastFakeTick!);
    _lastFakeTick = now;

    final extra = _ref.read(_extraStepsProvider) + 1;
    _ref.read(_extraStepsProvider.notifier).state = extra;

    final snapshot = FakeData.generateWalking(dt, stepCount: 6842 + extra);

    // Alimenta también los filtros de orientación en modo simulado --
    // así la pantalla de dirección (heading_screen.dart) funciona sin
    // depender de tener el ESP32-S3 conectado (demo/pruebas de UI).
    _ref.read(orientationProvider.notifier).processImuSample(
          now: now,
          gxDps: snapshot.gyroX,
          gyDps: snapshot.gyroY,
          gzDps: snapshot.gyroZ,
          ax: snapshot.accX,
          ay: snapshot.accY,
          az: snapshot.accZ,
          mx: snapshot.magX,
          my: snapshot.magY,
          mz: snapshot.magZ,
          fsr: snapshot.fsr,
        );

    final phase = _phaseClassifier.classify(snapshot.fsr);
    final stepEdge = _lastPhase == GaitPhase.swing && phase != GaitPhase.swing;
    _lastPhase = phase;

    final newData = SensorData.fromSnapshot(snapshot, gaitPhase: phase);

    state = newData;
    _publishAll(newData);
    _maybeRecordSample(
      fsr: snapshot.fsr,
      temperature: snapshot.temperature,
      accX: snapshot.accX, accY: snapshot.accY, accZ: snapshot.accZ,
      gyroX: snapshot.gyroX, gyroY: snapshot.gyroY, gyroZ: snapshot.gyroZ,
      roll: snapshot.roll, pitch: snapshot.pitch, yaw: snapshot.yaw,
      phase: phase,
      stepEdge: stepEdge,
    );
  }

  // ─────────────────────────────────────────────────────────
  // BLE DATA
  // ─────────────────────────────────────────────────────────

  void _startBleListener() {
    final ble = _ref.read(bleServiceProvider);
    debugPrint('[STEPS] _startBleListener: suscrito a ble.packetStream');

    /*
     * _lastPeak SOLO se re-fija en una conexion GATT genuinamente nueva,
     * nunca aqui. Antes se reseteaba en cada llamada a este metodo, que
     * se dispara en cada _restartFlow() -- y _restartFlow() se llama en
     * CADA resume de la app (ver didChangeAppLifecycleState), pase lo
     * que pase con la conexion BLE real. Resultado: minimizar/reabrir la
     * app a mitad de zancada borraba la base sin motivo, dando la
     * impresion de que el contador de pasos "no funcionaba".
     */
    _bleConnStateSub?.cancel();
    BleConnectionState? lastBleState;
    _bleConnStateSub = ble.connectionStateStream.listen((bleState) {
      if (bleState == BleConnectionState.connected &&
          lastBleState != BleConnectionState.connected) {
        _lastPeak = null;
        _stepArmed = true;
        _phaseClassifier.reset();
        _lastPhase = GaitPhase.swing;
        // Una reconexión no garantiza continuidad de orientación (el pie
        // pudo moverse mientras tanto) -- reempezar los filtros desde
        // cero evita arrastrar un estado de cuaternión obsoleto.
        _ref.read(orientationProvider.notifier).reset();
        debugPrint('[STEPS] Conexion BLE nueva -> base de pasos reseteada');
      } else if (bleState != BleConnectionState.connected &&
          lastBleState == BleConnectionState.connected &&
          isRecording) {
        // Sin esto, una desconexión a mitad de una grabación real dejaría
        // la sesión "activa" para siempre (ended_at = null) aunque ya no
        // vaya a llegar ninguna muestra más -- ni el usuario ni el CSV
        // exportado tendrían forma de saber que se cortó ahí.
        debugPrint('[RECORDING] BLE desconectado durante la grabación -> '
            'parada automática de la sesión');
        unawaited(stopRecording());
      }
      lastBleState = bleState;
    });

    _bleSub?.cancel();
    _bleSub = ble.packetStream.listen((packet) {
      if (!mounted) return;

      if (packet is SensorPacket) {
        // Fusión de orientación (Mahony+Madgwick, §7.1): solo con IMU
        // fresco en este paquete, para no reprocesar el mismo valor
        // repetido como si fuera una muestra nueva (ver cabecera de
        // packet_decoder.dart sobre fresh_mask). ts_ms es el reloj del
        // propio ESP32-S3 -- da un dt real entre muestras IMU sin el
        // jitter de la transmisión BLE que tendría DateTime.now() aquí.
        if (packet.imuFresh) {
          _ref.read(orientationProvider.notifier).processImuSample(
                now: DateTime.fromMillisecondsSinceEpoch(packet.tsMs),
                gxDps: packet.data.gyroX,
                gyDps: packet.data.gyroY,
                gzDps: packet.data.gyroZ,
                ax: packet.data.accX,
                ay: packet.data.accY,
                az: packet.data.accZ,
                mx: packet.data.magX,
                my: packet.data.magY,
                mz: packet.data.magZ,
                fsr: packet.data.fsr,
              );
        }

        final goal = _ref.read(stepGoalProvider);
        final newStepCount = _detectSteps(packet.data.fsr, packet.data.temperature);

        final phase = _phaseClassifier.classify(packet.data.fsr);
        final phaseStepEdge =
            _lastPhase == GaitPhase.swing && phase != GaitPhase.swing;
        _lastPhase = phase;

        final newData = SensorData(
          fsr: packet.data.fsr,
          temperature: packet.data.temperature,
          accX: packet.data.accX,
          accY: packet.data.accY,
          accZ: packet.data.accZ,
          gyroX: packet.data.gyroX,
          gyroY: packet.data.gyroY,
          gyroZ: packet.data.gyroZ,
          magX: packet.data.magX,
          magY: packet.data.magY,
          magZ: packet.data.magZ,
          roll: packet.data.roll,
          pitch: packet.data.pitch,
          yaw: packet.data.yaw,
          stepCount: newStepCount,
          stepGoal: goal,
          gaitPhase: phase,
        );

        state = newData;
        _publishAll(newData);
        _maybeRecordSample(
          fsr: packet.data.fsr,
          temperature: packet.data.temperature,
          accX: packet.data.accX, accY: packet.data.accY, accZ: packet.data.accZ,
          gyroX: packet.data.gyroX, gyroY: packet.data.gyroY, gyroZ: packet.data.gyroZ,
          roll: packet.data.roll, pitch: packet.data.pitch, yaw: packet.data.yaw,
          phase: phase,
          stepEdge: phaseStepEdge,
        );
      } else {
        debugPrint('[STEPS] Paquete recibido pero NO es SensorPacket: ${packet.runtimeType}');
      }
    });
  }

  void _stopAll() {
    _fakeTimer?.cancel();
    _fakeTimer = null;
    _bleSub?.cancel();
    _bleSub = null;
    _bleConnStateSub?.cancel();
    _bleConnStateSub = null;
  }

  // ─────────────────────────────────────────────────────────
  // GRABACIÓN DE SESIONES
  // ─────────────────────────────────────────────────────────
  // A diferencia del historial de pasos persistente (que solo se alimenta
  // de datos BLE reales, ver _detectSteps), una grabación SÍ puede hacerse
  // en modo simulado a propósito: sirve para poder generar una sesión de
  // ejemplo y sus gráficas (presión/temperatura/fase de marcha) sin
  // depender de tener el ESP32-S3 a mano. Cada sesión queda etiquetada con
  // su origen ('ble' o 'fake') para que eso quede siempre claro en el CSV
  // exportado.

  bool get isRecording => _recordingSessionId != null;

  Future<void> startRecording({String? label}) async {
    if (_recordingSessionId != null) return;

    final useFake = _ref.read(useFakeDataProvider);
    final history = _ref.read(historyServiceProvider);

    _recordingStartedAt = DateTime.now();
    try {
      _recordingSessionId = await history.startRecordingSession(
        source: useFake ? 'fake' : 'ble',
        label: label,
      );
    } catch (e) {
      debugPrint('[RECORDING] Error creando la sesión: $e');
      _recordingStartedAt = null;
      return;
    }

    _ref.read(isRecordingProvider.notifier).state = true;
    _ref.read(recordingStartedAtProvider.notifier).state = _recordingStartedAt;
    _ref.read(recordingStepCountProvider.notifier).state = 0;

    _recordingFlushTimer?.cancel();
    _recordingFlushTimer =
        Timer.periodic(const Duration(seconds: 2), (_) => _flushRecordingBuffer());
  }

  Future<void> stopRecording() async {
    if (_recordingSessionId == null) return;
    final sessionId = _recordingSessionId!;

    _recordingFlushTimer?.cancel();
    _recordingFlushTimer = null;
    await _flushRecordingBuffer();

    try {
      await _ref.read(historyServiceProvider).endRecordingSession(sessionId);
    } catch (e) {
      debugPrint('[RECORDING] Error cerrando la sesión: $e');
    }

    _recordingSessionId = null;
    _recordingStartedAt = null;
    _ref.read(isRecordingProvider.notifier).state = false;
    _ref.read(recordingStartedAtProvider.notifier).state = null;
    _ref.invalidate(recordingSessionsProvider);
  }

  Future<void> _flushRecordingBuffer() async {
    if (_recordingSessionId == null || _recordingBuffer.isEmpty) return;
    final sessionId = _recordingSessionId!;
    final toFlush = List<RecordingSample>.from(_recordingBuffer);
    _recordingBuffer.clear();

    try {
      await _ref
          .read(historyServiceProvider)
          .appendRecordingSamples(sessionId, toFlush);
    } catch (e) {
      debugPrint('[RECORDING] Error guardando ${toFlush.length} muestras: $e');
    }
  }

  void _maybeRecordSample({
    required List<double> fsr,
    required List<double> temperature,
    required double accX, required double accY, required double accZ,
    required double gyroX, required double gyroY, required double gyroZ,
    required double roll, required double pitch, required double yaw,
    required GaitPhase phase,
    required bool stepEdge,
  }) {
    if (_recordingSessionId == null || _recordingStartedAt == null) return;

    if (stepEdge) {
      _ref.read(recordingStepCountProvider.notifier).state++;
    }

    final tMs = DateTime.now().difference(_recordingStartedAt!).inMilliseconds;
    _recordingBuffer.add(RecordingSample(
      tMs: tMs,
      fsr: fsr,
      temperature: temperature,
      accX: accX, accY: accY, accZ: accZ,
      gyroX: gyroX, gyroY: gyroY, gyroZ: gyroZ,
      roll: roll, pitch: pitch, yaw: yaw,
      gaitPhase: phase,
      stepEdge: stepEdge,
    ));

    // No esperar al timer periódico si el buffer crece deprisa (flujo BLE
    // real a 30-50 Hz): vacía antes para no acumular miles de muestras en
    // memoria durante una grabación larga.
    if (_recordingBuffer.length >= 80) {
      unawaited(_flushRecordingBuffer());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopAll();
    _recordingFlushTimer?.cancel();
    super.dispose();
  }
}