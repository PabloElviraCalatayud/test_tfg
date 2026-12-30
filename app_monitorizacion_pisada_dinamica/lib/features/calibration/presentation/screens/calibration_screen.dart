// lib/features/calibration/presentation/screens/calibration_screen.dart
//
// Calibración inicial guiada del bias de giroscopio + fijado de la
// "dirección ideal" (ver documentacion/especificacion_tecnica_decisiones_
// diseno.md §7.2 y §7.3). Protocolo BLE: CAL_CMD_START / CAL_CMD_END
// (ver calibration_manager.c en el firmware) -- el ESP32-S3 solo mueve su
// máquina de estados (RUNNING_CONNECTED <-> CALIBRATING) para mantener
// los sensores encendidos; el cálculo del bias y su persistencia son
// responsabilidad de la app.
//
// Se llega aquí de dos formas (ver app_scaffold.dart y
// device_bottom_sheet.dart): automáticamente tras la primera conexión BLE
// si todavía no hay una calibración guardada, o a mano con el botón
// "Calibrar" en la hoja de dispositivo conectado.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/packet_decoder.dart';
import '../../../../core/services/ble_service.dart';
import '../../../../shared/providers/device_provider.dart';
import '../../../../shared/providers/orientation_provider.dart';
import '../../../../shared/providers/calibration_provider.dart';

// ─── Estado ──────────────────────────────────────────────────────────────────

enum CalFlowStep { idle, waitingStartAck, holding, waitingEndAck, success, error }

class CalFlowState {
  final CalFlowStep step;
  final double secondsRemaining;
  final String? errorMessage;

  const CalFlowState({
    this.step = CalFlowStep.idle,
    this.secondsRemaining = 0,
    this.errorMessage,
  });

  CalFlowState copyWith({
    CalFlowStep? step,
    double? secondsRemaining,
    String? errorMessage,
  }) =>
      CalFlowState(
        step: step ?? this.step,
        secondsRemaining: secondsRemaining ?? this.secondsRemaining,
        errorMessage: errorMessage,
      );
}

// ─── Notifier ────────────────────────────────────────────────────────────────

class CalFlowNotifier extends StateNotifier<CalFlowState> {
  final Ref _ref;

  /// Duración de la quietud guiada -- punto medio razonable entre "dar
  /// tiempo de sobra para que el pie esté realmente parado" y "no hacer
  /// esperar al usuario más de la cuenta". PLACEHOLDER pendiente de
  /// afinar si en pruebas reales resulta corta o larga de más.
  static const Duration holdDuration = Duration(seconds: 5);
  static const double _degToRad = math.pi / 180.0;

  StreamSubscription? _packetSub;
  Timer? _countdownTimer;
  double _sumGx = 0, _sumGy = 0, _sumGz = 0;
  int _count = 0;

  CalFlowNotifier(this._ref) : super(const CalFlowState());

  Future<void> start() async {
    if (state.step == CalFlowStep.waitingStartAck ||
        state.step == CalFlowStep.holding ||
        state.step == CalFlowStep.waitingEndAck) {
      return;
    }

    state = const CalFlowState(step: CalFlowStep.waitingStartAck);
    final ble = _ref.read(bleServiceProvider);

    try {
      await _sendCmdAndWaitAck(ble, PacketDecoder.buildCalStart(), kCalCmdStart);
    } catch (e) {
      state = CalFlowState(
        step: CalFlowStep.error,
        errorMessage: 'No se pudo iniciar la calibración: $e',
      );
      return;
    }

    _beginHolding(ble);
  }

  void _beginHolding(BleService ble) {
    _sumGx = _sumGy = _sumGz = 0;
    _count = 0;
    state = CalFlowState(
      step: CalFlowStep.holding,
      secondsRemaining: holdDuration.inMilliseconds / 1000.0,
    );

    _packetSub?.cancel();
    _packetSub = ble.packetStream.listen((packet) {
      // Media del giroscopio RAW (sin corregir de bias -- es justo lo que
      // se está estimando aquí), igual criterio que el detector de
      // inmovilidad continuo (ver stillness_detector.dart), pero como
      // promedio directo durante una quietud forzada por UI, no por una
      // condición AND automática.
      if (packet is SensorPacket && packet.imuFresh) {
        _sumGx += packet.data.gyroX * _degToRad;
        _sumGy += packet.data.gyroY * _degToRad;
        _sumGz += packet.data.gyroZ * _degToRad;
        _count++;
      }
    });

    final startedAt = DateTime.now();
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      final remaining = holdDuration - DateTime.now().difference(startedAt);
      if (remaining <= Duration.zero) {
        t.cancel();
        unawaited(_finishHolding(ble));
      } else {
        state = state.copyWith(secondsRemaining: remaining.inMilliseconds / 1000.0);
      }
    });
  }

  Future<void> _finishHolding(BleService ble) async {
    await _packetSub?.cancel();
    _packetSub = null;

    if (_count == 0) {
      state = const CalFlowState(
        step: CalFlowStep.error,
        errorMessage: 'No se recibió ningún dato IMU durante la calibración.',
      );
      return;
    }

    final gyroBiasX = _sumGx / _count;
    final gyroBiasY = _sumGy / _count;
    final gyroBiasZ = _sumGz / _count;

    // Yaw de Madgwick en el instante exacto en que termina la calibración
    // -- la "dirección ideal" fija de §7.3, capturada en el mismo gesto
    // del usuario, sin un botón "fijar dirección" aparte.
    final referenceYawRad =
        _ref.read(orientationProvider.notifier).currentMadgwickYawRad();

    state = state.copyWith(step: CalFlowStep.waitingEndAck);

    try {
      await _sendCmdAndWaitAck(ble, PacketDecoder.buildCalEnd(), kCalCmdEnd);
    } catch (e) {
      state = CalFlowState(
        step: CalFlowStep.error,
        errorMessage: 'No se pudo terminar la calibración: $e',
      );
      return;
    }

    await _ref.read(calibrationProvider.notifier).saveCalibration(
          gyroBiasX: gyroBiasX,
          gyroBiasY: gyroBiasY,
          gyroBiasZ: gyroBiasZ,
          referenceYawRad: referenceYawRad,
        );

    state = const CalFlowState(step: CalFlowStep.success);
  }

  /// Escribe un comando y espera su ACK -- la suscripción al stream se
  /// arma ANTES de escribir, para no perder una respuesta que llegase
  /// antes de que `firstWhere` empezara a escuchar.
  Future<void> _sendCmdAndWaitAck(
    BleService ble,
    Uint8List cmd,
    int expectedAckType,
  ) async {
    final ackFuture = ble.packetStream
        .firstWhere((p) => p is AckPacket && p.ackType == expectedAckType)
        .timeout(const Duration(seconds: 3));

    await ble.writeCmd(cmd);

    final ack = await ackFuture as AckPacket;
    if (ack.status != kCalStatusOk) {
      throw Exception('el ESP32-S3 devolvió un error (status=${ack.status})');
    }
  }

  void retry() {
    _packetSub?.cancel();
    _countdownTimer?.cancel();
    state = const CalFlowState();
  }

  @override
  void dispose() {
    _packetSub?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }
}

final calFlowProvider =
    StateNotifierProvider.autoDispose<CalFlowNotifier, CalFlowState>(
  (ref) => CalFlowNotifier(ref),
);

// ─── UI ─────────────────────────────────────────────────────────────────────

class CalibrationScreen extends ConsumerWidget {
  const CalibrationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(calFlowProvider);
    final notifier = ref.read(calFlowProvider.notifier);
    final device = ref.watch(deviceProvider);
    final isConnected = device.status == DeviceStatus.connected;

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      appBar: AppBar(
        title: const Text('Calibración'),
        backgroundColor: AppColors.bgPrimary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: !isConnected
                ? const _NotConnectedContent()
                : _StepContent(flow: flow, notifier: notifier),
          ),
        ),
      ),
    );
  }
}

class _NotConnectedContent extends StatelessWidget {
  const _NotConnectedContent();

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: const [
          Icon(Icons.sensors_off_outlined, color: AppColors.textDisabled, size: 48),
          SizedBox(height: 16),
          Text(
            'Conecta el sensor por Bluetooth antes de calibrar.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
        ],
      );
}

class _StepContent extends StatelessWidget {
  final CalFlowState flow;
  final CalFlowNotifier notifier;
  const _StepContent({required this.flow, required this.notifier});

  @override
  Widget build(BuildContext context) {
    switch (flow.step) {
      case CalFlowStep.idle:
        return _IdleStep(onStart: notifier.start);

      case CalFlowStep.waitingStartAck:
      case CalFlowStep.waitingEndAck:
        return const _BusyStep(
          message: 'Hablando con el sensor...',
        );

      case CalFlowStep.holding:
        return _HoldingStep(secondsRemaining: flow.secondsRemaining);

      case CalFlowStep.success:
        return const _SuccessStep();

      case CalFlowStep.error:
        return _ErrorStep(
          message: flow.errorMessage ?? 'Error desconocido',
          onRetry: notifier.retry,
        );
    }
  }
}

class _IdleStep extends StatelessWidget {
  final VoidCallback onStart;
  const _IdleStep({required this.onStart});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.accessibility_new, color: AppColors.accent, size: 56),
          const SizedBox(height: 20),
          const Text(
            'Antes de empezar, apoya el pie en el suelo y '
            'mantenlo completamente quieto.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 15, height: 1.4),
          ),
          const SizedBox(height: 8),
          const Text(
            'Esto fija el punto de partida del giroscopio y la '
            'dirección que la app usará como referencia al caminar.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 28),
          _BigButton(
            label: 'Pie quieto, empezar',
            color: AppColors.accent,
            onTap: onStart,
          ),
        ],
      );
}

class _BusyStep extends StatelessWidget {
  final String message;
  const _BusyStep({required this.message});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: AppColors.accent),
          const SizedBox(height: 20),
          Text(message, style: const TextStyle(color: AppColors.textSecondary)),
        ],
      );
}

class _HoldingStep extends StatelessWidget {
  final double secondsRemaining;
  const _HoldingStep({required this.secondsRemaining});

  @override
  Widget build(BuildContext context) {
    final total = CalFlowNotifier.holdDuration.inMilliseconds / 1000.0;
    final double progress = (1.0 - (secondsRemaining / total)).clamp(0.0, 1.0).toDouble();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 140,
          height: 140,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 140,
                height: 140,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 6,
                  backgroundColor: AppColors.bgCardAlt,
                  color: AppColors.accent,
                ),
              ),
              Text(
                secondsRemaining.ceil().toString(),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 44,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'NO MUEVAS EL PIE',
          style: TextStyle(
            color: AppColors.accent,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }
}

class _SuccessStep extends StatelessWidget {
  const _SuccessStep();

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_outline, color: AppColors.success, size: 56),
          const SizedBox(height: 20),
          const Text(
            'Calibración completada',
            style: TextStyle(
                color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 28),
          _BigButton(
            label: 'Continuar',
            color: AppColors.success,
            onTap: () => Navigator.pop(context),
          ),
        ],
      );
}

class _ErrorStep extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorStep({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: AppColors.danger, size: 48),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.danger, fontSize: 13),
          ),
          const SizedBox(height: 24),
          _BigButton(
            label: 'Reintentar',
            color: AppColors.warning,
            onTap: onRetry,
          ),
        ],
      );
}

class _BigButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _BigButton({required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withOpacity(0.4)),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
}
