#include <stdlib.h>
#include <stdbool.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

#include "esp_err.h"
#include "esp_log.h"
#include "esp_pm.h"
#include "esp_timer.h"

#include "system_state.h"
#include "ble_transport.h"
#include "ota_manager.h"
#include "calibration_manager.h"
#include "packet_builder.h"

#define USE_REAL_SENSORS 1

#if USE_REAL_SENSORS
  #include "sensor_manager.h"
#else
  #include "ads1115_mock.h"
  #include "lsm9ds1_mock.h"
#endif

static const char *TAG = "MAIN";

/*
 * Tasa de PAQUETE, no de refresco por sensor: el ADS1115 (software
 * polling, sin pin ALRT, I2C a 100kHz -- ver documentacion/
 * especificacion_tecnica_decisiones_diseno.md) no puede refrescar sus 16
 * canales a 120Hz. El paquete sale siempre a este ritmo fijo y completo;
 * fresh_mask (packet_builder.h) le dice al receptor que bloque es dato
 * nuevo en cada paquete.
 */
#define PKT_TICK_HZ            120
#define PKT_TICK_PERIOD_US     (1000000 / PKT_TICK_HZ)
#define TELEMETRY_WINDOW_TICKS PKT_TICK_HZ  /* ~1s de ventana para el reporte de Hz real */

static void packet_tick_cb(void *arg) {
  xTaskNotifyGive((TaskHandle_t)arg);
}

#if !USE_REAL_SENSORS
/*
 * Réplica del esquema de 4 ADS1115 (12 canales FSR + 4 canales termistor)
 * usado por sensor_manager, pero con lecturas simuladas para poder probar
 * sin hardware conectado.
 */
#define MOCK_ADS1115_NUM_DEVICES       4
#define MOCK_ADS1115_FSR_DEVICE_COUNT  3
#define MOCK_ADS1115_TEMP_DEVICE_INDEX 3

static const uint8_t MOCK_ADC_I2C_ADDR[MOCK_ADS1115_NUM_DEVICES] = {
  ADS1115_ADDR_GND,
  ADS1115_ADDR_VCC,
  ADS1115_ADDR_SDA,
  ADS1115_ADDR_SCL,
};

static ads1115_handle_t s_mock_adc[MOCK_ADS1115_NUM_DEVICES];

static void mock_read_adc(sensor_data_t *data) {
  ads1115_result_t res;
  int fsr_idx = 0;

  for (int dev = 0; dev < MOCK_ADS1115_FSR_DEVICE_COUNT; dev++) {
    ads1115_mock_read_all(s_mock_adc[dev], &res);

    for (int ch = 0; ch < ADS1115_NUM_CHANNELS; ch++) {
      data->pressure_raw[fsr_idx] = res.raw[ch];

      ESP_LOGI(
        TAG,
        "FSR[%2d] addr=0x%02X ch=%d  raw=%d",
        fsr_idx, MOCK_ADC_I2C_ADDR[dev], ch, res.raw[ch]
      );

      fsr_idx++;
    }
  }

  ads1115_mock_read_all(s_mock_adc[MOCK_ADS1115_TEMP_DEVICE_INDEX], &res);

  for (int ch = 0; ch < NUM_THERMISTOR_SENSORS; ch++) {
    data->thermistor_raw[ch] = res.raw[ch];

    ESP_LOGI(
      TAG,
      "NTC[%d] addr=0x%02X ch=%d  raw=%d",
      ch, MOCK_ADC_I2C_ADDR[MOCK_ADS1115_TEMP_DEVICE_INDEX], ch, res.raw[ch]
    );
  }
}
#endif

static void app_task(void *arg) {
  uint8_t pkt_buf[PKT_SENSOR_SIZE];
  size_t pkt_len;

  sensor_data_t data;

#if USE_REAL_SENSORS
  sensor_frame_t frame;
  uint32_t last_imu_seq = 0;
  uint32_t last_adc_seq = 0;
  bool     first_frame  = true;
#else
  lsm9ds1_data_t imu;
#endif

  /* Telemetria: Hz real conseguido vs PKT_TICK_HZ teorico + tasa de
   * descarte de la cola BLE, para poder decidir si la perdida de muestras
   * es asumible o hace falta bajar la frecuencia / anadir mas margen. */
  uint32_t window_sent_before    = 0;
  uint32_t window_dropped_before = 0;
  int64_t  window_start_us       = esp_timer_get_time();
  uint32_t tick_count             = 0;

  while (1) {

    /* Despertado por packet_tick_cb (esp_timer), no por los propios
     * sensores: el paquete sale siempre al mismo ritmo fijo aunque el ADC
     * todavia no tenga dato nuevo (ver fresh_mask mas abajo). */
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);

    if (system_state_get() == SYS_STATE_OTA) {
      /* El propio esp_timer vuelve a despertar esta task en el siguiente
       * tick; no hace falta vTaskDelay aqui. */
      continue;
    }

    system_state_t st = system_state_get();

    if (st != SYS_STATE_RUNNING_CONNECTED && st != SYS_STATE_CALIBRATING) {
      /* Nadie va a recibir el paquete: no merece la pena construirlo.
       * CALIBRATING tambien envia -- la app necesita el stream crudo del
       * IMU para medir el bias (ver especificacion_tecnica_decisiones_
       * diseno.md §7). */
      continue;
    }

    uint8_t fresh_mask = 0;

#if USE_REAL_SENSORS

    if (!sensor_manager_get_frame(&frame)) {
      continue;
    }

    if (first_frame || frame.imu_seq != last_imu_seq) {
      fresh_mask |= PKT_FRESH_IMU;
      last_imu_seq = frame.imu_seq;
    }

    if (first_frame || frame.adc_seq != last_adc_seq) {
      fresh_mask |= PKT_FRESH_ADC;
      last_adc_seq = frame.adc_seq;
    }

    first_frame = false;

    data.accel_x = frame.ax;
    data.accel_y = frame.ay;
    data.accel_z = frame.az;

    data.gyro_x = frame.gx;
    data.gyro_y = frame.gy;
    data.gyro_z = frame.gz;

    data.mag_x = frame.mx;
    data.mag_y = frame.my;
    data.mag_z = frame.mz;

    for (int i = 0; i < NUM_PRESSURE_SENSORS; i++) {
      data.pressure_raw[i] = frame.pressure_raw[i];
    }

    for (int i = 0; i < NUM_THERMISTOR_SENSORS; i++) {
      data.thermistor_raw[i] = frame.thermistor_raw[i];
    }

#else

    lsm9ds1_mock_read(&imu);

    /* lsm9ds1_mock sigue devolviendo unidades fisicas (driver legacy,
     * no forma parte del path real); se castea a int16 solo para que
     * esta rama de mock compile con el formato RAW del paquete. */
    data.accel_x = (int16_t)imu.ax;
    data.accel_y = (int16_t)imu.ay;
    data.accel_z = (int16_t)imu.az;

    data.gyro_x = (int16_t)imu.gx;
    data.gyro_y = (int16_t)imu.gy;
    data.gyro_z = (int16_t)imu.gz;

    data.mag_x = (int16_t)imu.mx;
    data.mag_y = (int16_t)imu.my;
    data.mag_z = (int16_t)imu.mz;

    mock_read_adc(&data);

    /* El mock genera dato nuevo en cada llamada, no hay nocion de "stale"
     * que valga la pena simular aqui. */
    fresh_mask = PKT_FRESH_IMU | PKT_FRESH_ADC;

#endif

    if (packet_build_sensor(&data, fresh_mask, pkt_buf, &pkt_len)) {
      das_ble_notify(pkt_buf, (uint16_t)pkt_len);
    }

    /* Telemetria cada ~1s (TELEMETRY_WINDOW_TICKS a PKT_TICK_HZ): Hz real
     * conseguido vs el objetivo y tasa de descarte de la cola BLE. */
    tick_count++;

    if (tick_count >= TELEMETRY_WINDOW_TICKS) {
      ble_tx_stats_t stats = das_ble_get_tx_stats();

      uint32_t sent_delta    = stats.sent    - window_sent_before;
      uint32_t dropped_delta = stats.dropped - window_dropped_before;
      int64_t  now_us        = esp_timer_get_time();
      double   elapsed_s     = (now_us - window_start_us) / 1e6;
      double   real_hz       = (elapsed_s > 0) ? (sent_delta / elapsed_s) : 0;
      uint32_t attempted     = sent_delta + dropped_delta;
      double   drop_pct      = (attempted > 0) ? (100.0 * dropped_delta / attempted) : 0;

      ESP_LOGI(
        TAG,
        "BLE %s | %.1fHz real (objetivo %dHz) | enviados=%u descartados=%u (%.1f%%) en %.2fs",
        das_ble_is_connected() ? "OK" : "no conn",
        real_hz, PKT_TICK_HZ,
        (unsigned int)sent_delta, (unsigned int)dropped_delta, drop_pct, elapsed_s
      );

      window_sent_before    = stats.sent;
      window_dropped_before = stats.dropped;
      window_start_us       = now_us;
      tick_count            = 0;
    }
  }
}

#define PM_MIN_FREQ_MHZ_IDLE       40  /* RUNNING_ADVERTISING: sin sensores, sin conexion */
#define PM_MIN_FREQ_MHZ_ACTIVE     80  /* resto de estados: deja margen a I2C/BLE/120Hz   */

/*
 * Ajusta el suelo de la DFS por estado (ver especificacion_tecnica_
 * decisiones_diseno.md §4.2). En RUNNING_ADVERTISING no hay sensores ni
 * conexion -- la CPU esta genuinamente ociosa entre eventos de advertising
 * y puede bajar mas sin arriesgar ningun plazo. En el resto de estados
 * (RUNNING_CONNECTED con sensores+despacho a 120Hz, CALIBRATING, OTA...)
 * se mantiene el suelo de 80MHz: el DFS ya sube a max_freq_mhz en cuanto
 * hay trabajo real, asi que bajar el suelo ahi apenas ahorra y si arriesga
 * incumplir el tick de 8.33ms o el timing de NimBLE.
 */
static void on_state_change_pm(system_state_t new_state) {
  int min_freq = (new_state == SYS_STATE_RUNNING_ADVERTISING)
                   ? PM_MIN_FREQ_MHZ_IDLE
                   : PM_MIN_FREQ_MHZ_ACTIVE;

  esp_err_t err = esp_pm_configure(&(esp_pm_config_t){
    .max_freq_mhz = 160,
    .min_freq_mhz = min_freq,
    .light_sleep_enable = true,
  });

  if (err != ESP_OK) {
    ESP_LOGW(TAG, "esp_pm_configure (min=%dMHz) fallo: %s", min_freq, esp_err_to_name(err));
  }
}

void app_main(void) {
  ESP_LOGI(
    TAG,
    "=== ESP32-S3 DAS arrancando ==="
  );

  /*
   * Configuracion inicial de la DFS a 80MHz de suelo (estado seguro antes
   * de que exista ningun system_state todavia); on_state_change_pm la
   * reajusta por estado en cuanto arranca la maquina de estados.
   *
   * No se usa ESP_ERROR_CHECK: si el toolchain/sdkconfig de turno no
   * tiene PM_ENABLE o FREERTOS_USE_TICKLESS_IDLE activos, esp_pm_configure
   * devuelve ESP_ERR_NOT_SUPPORTED. Es solo un ahorro de energia, no una
   * dependencia del resto del sistema -- abortar el arranque por esto
   * dejaria la placa en bucle de reinicio por una desincronizacion de
   * configuracion, perdiendo BLE/sensores/consola sin necesidad.
   */
  esp_err_t pm_err = esp_pm_configure(&(esp_pm_config_t){
    .max_freq_mhz = 160,
    .min_freq_mhz = PM_MIN_FREQ_MHZ_ACTIVE,
    .light_sleep_enable = true,
  });

  if (pm_err != ESP_OK) {
    ESP_LOGW(TAG, "esp_pm_configure inicial fallo: %s", esp_err_to_name(pm_err));
  }

  /*
   * NimBLE imprime una linea por cada "GATT procedure initiated" (osea,
   * por cada notificacion BLE que mandamos). A la tasa de envio actual
   * eso inunda la consola sin aportar nada que no sepamos ya; se deja
   * en WARN para seguir viendo errores reales del stack BLE.
   */
  esp_log_level_set("NimBLE", ESP_LOG_WARN);

  system_state_init();
  system_state_register_cb(on_state_change_pm);

  if (das_ble_init() != ESP_OK) {

    ESP_LOGE(
      TAG,
      "BLE init failed"
    );

    return;
  }

  if (ota_manager_init() != ESP_OK) {

    ESP_LOGE(
      TAG,
      "OTA init failed"
    );

    return;
  }

  if (calibration_manager_init() != ESP_OK) {

    ESP_LOGE(
      TAG,
      "Calibration manager init failed"
    );

    return;
  }

  packet_builder_init();

#if USE_REAL_SENSORS

  /*
    Sensor manager:
    - crea I2C
    - inicializa IMU
    - inicializa los 4 ADS1115 (12 canales FSR + 4 canales termistor)
    - crea tasks de adquisición (IMU y ADC) que muestran las lecturas
      por consola
  */
  sensor_manager_init();

#else

  for (int i = 0; i < MOCK_ADS1115_NUM_DEVICES; i++) {
    ads1115_config_t ads_cfg = {
      .bus = NULL,
      .addr = MOCK_ADC_I2C_ADDR[i],
      .fsr = ADS1115_FSR_4096MV,
      .data_rate = ADS1115_DR_128SPS
    };

    ads1115_mock_init(
      &ads_cfg,
      &s_mock_adc[i]
    );
  }

  lsm9ds1_config_t imu_cfg = {
    .bus = NULL,
    .scl_hz = 400000
  };

  lsm9ds1_mock_init(
    &imu_cfg
  );

#endif

  /* Arranca muestreando y anunciando por BLE, todavia sin conexion --
   * ver system_state.h para el resto de sub-estados RUNNING_*. */
  system_state_set(
    SYS_STATE_RUNNING_ADVERTISING
  );

  TaskHandle_t app_task_handle;

  xTaskCreate(
    app_task,
    "app_task",
    6144,
    NULL,
    5,
    &app_task_handle
  );

  /*
   * app_task despierta por este esp_timer periodico, no por evento de
   * sensor: es lo que fija el ritmo de paquete a 120Hz (ver comentario
   * junto a PKT_TICK_HZ). Se usa esp_timer y no vTaskDelay/vTaskDelayUntil
   * porque CONFIG_FREERTOS_HZ=100 (tick de 10ms) no puede expresar un
   * periodo de ~8.3ms -- subir el tick de FreeRTOS afectaria a la
   * resolucion de todos los vTaskDelay del firmware, asi que se evita.
   */
  const esp_timer_create_args_t pkt_tick_args = {
    .callback = packet_tick_cb,
    .arg      = (void *)app_task_handle,
    .name     = "pkt_tick",
  };

  esp_timer_handle_t pkt_tick_timer;
  ESP_ERROR_CHECK(esp_timer_create(&pkt_tick_args, &pkt_tick_timer));
  ESP_ERROR_CHECK(esp_timer_start_periodic(pkt_tick_timer, PKT_TICK_PERIOD_US));

  ESP_LOGI(
    TAG,
    "Listo. Conectate a BLE"
  );
}
