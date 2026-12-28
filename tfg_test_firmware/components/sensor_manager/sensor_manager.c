#include "sensor_manager.h"
#include "imu_driver.h"
#include "ads1115.h"
#include "system_state.h"

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/semphr.h"

#include "driver/i2c_master.h"
#include "esp_log.h"

#include <stdio.h>
#include <string.h>

#define I2C_PORT0 I2C_NUM_0
#define I2C_SDA0  GPIO_NUM_8
#define I2C_SCL0  GPIO_NUM_9

#define I2C_PORT1 I2C_NUM_1
#define I2C_SDA1  GPIO_NUM_4
#define I2C_SCL1  GPIO_NUM_5

/* Igual que en el hardware de referencia que sí funciona con los 4 ADS1115:
 * 100 kHz es mas robusto en breadboard/cableado largo que 400 kHz. */
#define I2C_FREQ_HZ 100000

static const char *TAG = "SENSOR_MGR";

/*
 * El ADS1115 solo tiene 4 entradas single-ended. En vez de poner los 4
 * chips en un unico bus con 4 direcciones distintas (lo que exige atar
 * ADDR a SDA/SCL en dos de ellos -- un cableado delicado que si falla
 * puede tumbar el bus entero), se usan 2 buses I2C fisicos, con 2 chips
 * por bus en las direcciones simples GND/VCC (0x48/0x49). Los primeros
 * 3 chips (12 canales) alimentan los FSR y el 4º chip (4 canales) los
 * termistores.
 */
#define ADS1115_NUM_DEVICES        4
#define ADS1115_FSR_DEVICE_COUNT   3
#define ADS1115_TEMP_DEVICE_INDEX  3

#define FSR_V_REF           3.3f     /* tensión de alimentación del divisor FSR */
#define FSR_PRESSURE_MAX_G  10000u   /* fondo de escala real del sensor: 10 kg. Solo
                                       * se usa para el log de consola (el paquete BLE
                                       * manda la cuenta RAW). Debe coincidir con
                                       * kFsrPressureMaxG en sensor_calibration.dart */

#define NTC_V_REF           3.3f
#define NTC_R_REF_OHM       10000.0f

static const uint8_t ADC_I2C_ADDR[ADS1115_NUM_DEVICES] = {
  ADS1115_ADDR_GND, ADS1115_ADDR_VCC,
  ADS1115_ADDR_GND, ADS1115_ADDR_VCC,
};

/* A que bus fisico (0 = GPIO8/9, 1 = GPIO4/5) pertenece cada chip */
static const uint8_t ADC_I2C_BUS[ADS1115_NUM_DEVICES] = {
  0, 0,
  1, 1,
};

static ads1115_handle_t s_adc[ADS1115_NUM_DEVICES];

static sensor_frame_t frame;

static SemaphoreHandle_t mutex;

static TaskHandle_t imu_task_handle;
static TaskHandle_t adc_task_handle;
static TaskHandle_t console_task_handle;

/*
 * Orquestacion de imu_task/adc_task ligada a la maquina de estados
 * (system_state): se crean al entrar en cualquier sub-estado RUNNING_* y
 * se destruyen de forma ordenada al entrar en IDLE/ERROR, para que nunca
 * haya dos tareas compitiendo por el mismo bus I2C. console_task no toca
 * hardware (solo lee `frame` y hace log), asi que se deja fuera de este
 * ciclo y sigue corriendo siempre que CONFIG_DAS_ENABLE_CONSOLE_TASK este
 * activo.
 */
static volatile bool   s_tasks_should_run = false;
static bool            s_tasks_active     = false;
static SemaphoreHandle_t s_stop_sem       = NULL;  /* contador, una señal por tarea al salir */

#define NUM_HW_SENSOR_TASKS 2  /* imu_task + adc_task */

static void on_system_state_change(system_state_t new_state);

static void imu_task(void *arg) {
  imu_data_t data;

  while (1) {

    /*
     * Se comprueba al principio de cada iteracion, nunca a mitad de una
     * transaccion I2C en curso: la iteracion actual siempre termina de
     * escribir su dato antes de que la tarea pueda auto-eliminarse.
     */
    if (!s_tasks_should_run) {
      xSemaphoreGive(s_stop_sem);
      vTaskDelete(NULL);
    }

    if (imu_driver_read(&data) == ESP_OK) {

      xSemaphoreTake(mutex, portMAX_DELAY);

      frame.ax = data.ax;
      frame.ay = data.ay;
      frame.az = data.az;

      frame.gx = data.gx;
      frame.gy = data.gy;
      frame.gz = data.gz;

      frame.mx = data.mx;
      frame.my = data.my;
      frame.mz = data.mz;

      frame.imu_seq++;

      xSemaphoreGive(mutex);
    }

    vTaskDelay(pdMS_TO_TICKS(20));
  }
}

static void adc_task(void *arg) {
  ads1115_result_t res;
  int16_t pressure_raw[SM_NUM_FSR_SENSORS];
  int16_t thermistor_raw[SM_NUM_THERMISTOR_SENSORS];

  while (1) {

    if (!s_tasks_should_run) {
      xSemaphoreGive(s_stop_sem);
      vTaskDelete(NULL);
    }

    int fsr_idx = 0;
    for (int dev = 0; dev < ADS1115_FSR_DEVICE_COUNT; dev++) {

      if (ads1115_read_all(s_adc[dev], &res) == ESP_OK) {

        for (int ch = 0; ch < ADS1115_NUM_CHANNELS; ch++) {
          pressure_raw[fsr_idx] = res.raw[ch];

          /* Conversion SOLO para el log de depuracion; el paquete BLE
           * manda pressure_raw[] tal cual, sin convertir. */
          ESP_LOGD(
            TAG,
            "FSR[%2d] bus=%d addr=0x%02X ch=%d  raw=%d  V=%.3fV  P=%u g",
            fsr_idx, ADC_I2C_BUS[dev], ADC_I2C_ADDR[dev], ch,
            res.raw[ch], res.voltage[ch],
            (unsigned int)ads1115_voltage_to_grams(res.voltage[ch], FSR_V_REF, FSR_PRESSURE_MAX_G)
          );

          fsr_idx++;
        }

      } else {

        ESP_LOGW(
          TAG, "Fallo lectura ADS1115 FSR bus=%d addr=0x%02X",
          ADC_I2C_BUS[dev], ADC_I2C_ADDR[dev]
        );

        for (int ch = 0; ch < ADS1115_NUM_CHANNELS; ch++) {
          pressure_raw[fsr_idx++] = 0;
        }
      }
    }

    if (ads1115_read_all(s_adc[ADS1115_TEMP_DEVICE_INDEX], &res) == ESP_OK) {

      for (int ch = 0; ch < SM_NUM_THERMISTOR_SENSORS; ch++) {
        thermistor_raw[ch] = res.raw[ch];

        ESP_LOGD(
          TAG,
          "NTC[%d] bus=%d addr=0x%02X ch=%d  raw=%d  V=%.3fV  T=%.1f C",
          ch, ADC_I2C_BUS[ADS1115_TEMP_DEVICE_INDEX],
          ADC_I2C_ADDR[ADS1115_TEMP_DEVICE_INDEX], ch,
          res.raw[ch], res.voltage[ch],
          ads1115_ntc_to_celsius(res.voltage[ch], NTC_V_REF, NTC_R_REF_OHM)
        );
      }

    } else {

      ESP_LOGW(
        TAG, "Fallo lectura ADS1115 NTC bus=%d addr=0x%02X",
        ADC_I2C_BUS[ADS1115_TEMP_DEVICE_INDEX],
        ADC_I2C_ADDR[ADS1115_TEMP_DEVICE_INDEX]
      );

      for (int ch = 0; ch < SM_NUM_THERMISTOR_SENSORS; ch++) {
        thermistor_raw[ch] = 0;
      }
    }

    xSemaphoreTake(mutex, portMAX_DELAY);

    memcpy(frame.pressure_raw, pressure_raw, sizeof(pressure_raw));
    memcpy(frame.thermistor_raw, thermistor_raw, sizeof(thermistor_raw));
    frame.adc_seq++;

    xSemaphoreGive(mutex);

    vTaskDelay(pdMS_TO_TICKS(200));
  }
}

/*
 * Volcado por consola en tiempo real. IMU, FSR y termistores se leen a
 * ritmos distintos (20/200 ms) en tasks separadas; en vez de que cada
 * una imprima por su cuenta (ilegible, se intercalan sin orden), esta
 * task toma una unica foto de `frame` y la imprime en UNA linea, a un
 * ritmo fijo y lento (2 Hz) para poder seguirla a simple vista.
 */
static void console_task(void *arg) {
  sensor_frame_t snap;

  while (1) {
    xSemaphoreTake(mutex, portMAX_DELAY);
    snap = frame;
    xSemaphoreGive(mutex);

    /*
     * snap.pressure_raw/thermistor_raw son cuentas RAW (lo que se manda
     * por BLE). Aqui se reconvierten SOLO para que el log de consola siga
     * siendo legible en el banco de pruebas; el paquete BLE nunca lleva
     * estos valores convertidos.
     */
    char fsr_str[SM_NUM_FSR_SENSORS * 7 + 1];
    int  pos = 0;
    for (int i = 0; i < SM_NUM_FSR_SENSORS; i++) {
      float v = ads1115_raw_to_voltage(snap.pressure_raw[i], ADS1115_FSR_4096MV);
      uint32_t grams = ads1115_voltage_to_grams(v, FSR_V_REF, FSR_PRESSURE_MAX_G);
      pos += snprintf(
        fsr_str + pos, sizeof(fsr_str) - pos,
        "%s%u", (i == 0) ? "" : " ", (unsigned int)grams
      );
    }

    char ntc_str[SM_NUM_THERMISTOR_SENSORS * 7 + 1];
    pos = 0;
    for (int i = 0; i < SM_NUM_THERMISTOR_SENSORS; i++) {
      float v = ads1115_raw_to_voltage(snap.thermistor_raw[i], ADS1115_FSR_4096MV);
      float celsius = ads1115_ntc_to_celsius(v, NTC_V_REF, NTC_R_REF_OHM);
      pos += snprintf(
        ntc_str + pos, sizeof(ntc_str) - pos,
        "%s%.1f", (i == 0) ? "" : " ", celsius
      );
    }

    ESP_LOGI(
      TAG,
      "IMU_raw A[%d %d %d] G[%d %d %d] M[%d %d %d] | FSR(g)[%s] | NTC(C)[%s]",
      snap.ax, snap.ay, snap.az,
      snap.gx, snap.gy, snap.gz,
      snap.mx, snap.my, snap.mz,
      fsr_str, ntc_str
    );

    vTaskDelay(pdMS_TO_TICKS(500));
  }
}

static i2c_master_bus_handle_t create_bus(
  i2c_port_t port,
  gpio_num_t sda,
  gpio_num_t scl
) {
  i2c_master_bus_handle_t bus;

  i2c_master_bus_config_t cfg = {
    .i2c_port = port,
    .sda_io_num = sda,
    .scl_io_num = scl,
    .clk_source = I2C_CLK_SRC_DEFAULT,
    .glitch_ignore_cnt = 7,
    .flags.enable_internal_pullup = true
  };

  ESP_ERROR_CHECK(
    i2c_new_master_bus(&cfg, &bus)
  );

  return bus;
}

/* Escanea el bus y vuelca por consola que direcciones responden de
 * verdad, para poder diagnosticar cableado sin herramientas externas. */
static void scan_bus(i2c_master_bus_handle_t bus, int bus_index) {
  ESP_LOGI(TAG, "Escaneando bus I2C %d...", bus_index);

  for (uint8_t addr = 0x03; addr < 0x78; addr++) {
    if (i2c_master_probe(bus, addr, 50) == ESP_OK) {
      ESP_LOGI(TAG, "  bus %d: dispositivo encontrado en 0x%02X", bus_index, addr);
    }
  }
}

void sensor_manager_init(void) {
  i2c_master_bus_handle_t bus0 = create_bus(I2C_PORT0, I2C_SDA0, I2C_SCL0);
  i2c_master_bus_handle_t bus1 = create_bus(I2C_PORT1, I2C_SDA1, I2C_SCL1);
  i2c_master_bus_handle_t buses[2] = { bus0, bus1 };

  scan_bus(bus0, 0);
  scan_bus(bus1, 1);

  /*
   * No se aborta si el IMU no responde: igual que con el ADS1115 justo
   * debajo, puede que la PCB sensorizada todavia no este conectada (ej.
   * bring-up de la placa sola). imu_task ya comprueba el resultado de
   * cada imu_driver_read() y simplemente no actualiza frame si falla,
   * asi que dejar el IMU "no disponible" tras un fallo aqui es seguro.
   */
  esp_err_t imu_err = imu_driver_init(bus0);
  if (imu_err != ESP_OK) {
    ESP_LOGW(TAG, "IMU no disponible en bus0 (err=0x%x), se omite", imu_err);
  }

  for (int i = 0; i < ADS1115_NUM_DEVICES; i++) {
    ads1115_config_t adc_cfg = {
      .bus = buses[ADC_I2C_BUS[i]],
      .addr = ADC_I2C_ADDR[i],
      .fsr = ADS1115_FSR_4096MV,
      /*
       * 860SPS en vez de 128SPS: baja la espera de conversion por canal
       * de ~10ms a ~2ms (tabla DR_WAIT_MS de ads1115.c) -- es el reloj
       * interno del ADC, no toca el bus I2C, asi que no reintroduce el
       * problema de fiabilidad que forzo bajar el I2C a 100kHz. Libera
       * ~128ms de cada ciclo de 200ms de adc_task para que la CPU pueda
       * entrar en light-sleep.
       */
      .data_rate = ADS1115_DR_860SPS,
    };

    /*
     * No se aborta si un ADS1115 no responde: puede que ese chip todavia
     * no este cableado (ej. bring-up parcial de los 16 canales). Se deja
     * su handle a NULL y adc_task lo detecta y lo omite en cada lectura.
     */
    esp_err_t err = ads1115_init(&adc_cfg, &s_adc[i]);
    if (err != ESP_OK) {
      ESP_LOGW(
        TAG,
        "ADS1115 bus=%d addr=0x%02X no disponible (err=0x%x), se omite",
        ADC_I2C_BUS[i], ADC_I2C_ADDR[i], err
      );
      s_adc[i] = NULL;
    }
  }

  mutex = xSemaphoreCreateMutex();
  s_stop_sem = xSemaphoreCreateCounting(NUM_HW_SENSOR_TASKS, 0);

#if CONFIG_DAS_ENABLE_CONSOLE_TASK
  xTaskCreate(
    console_task,
    "console_task",
    4096,
    NULL,
    3,
    &console_task_handle
  );
#endif

  /*
   * imu_task/adc_task NO se crean aqui: las arranca/para el callback de
   * system_state segun el estado entre en/salga de un RUNNING_* (ver
   * on_system_state_change). El primer arranque ocurre cuando main.c
   * llama a system_state_set(SYS_STATE_RUNNING_ADVERTISING) tras esta
   * funcion.
   */
  system_state_register_cb(on_system_state_change);
}

/* ── Arranque/parada ordenados ligados a la maquina de estados ──────────── */

void sensor_manager_start(void) {
  if (s_tasks_active) return;

  s_tasks_should_run = true;

  xTaskCreate(
    imu_task,
    "imu_task",
    4096,
    NULL,
    5,
    &imu_task_handle
  );

  xTaskCreate(
    adc_task,
    "adc_task",
    4096,
    NULL,
    4,
    &adc_task_handle
  );

  s_tasks_active = true;
  ESP_LOGI(TAG, "Tareas de sensores (IMU/ADC) iniciadas");
}

void sensor_manager_stop(void) {
  if (!s_tasks_active) return;

  s_tasks_should_run = false;

  /*
   * Cada tarea se auto-elimina (vTaskDelete(NULL)) tras comprobar el flag
   * al principio de su propia iteracion, nunca a mitad de una transaccion
   * I2C -- por eso se espera aqui a que ambas den la señal de salida en
   * vez de borrarlas directamente desde fuera.
   */
  for (int i = 0; i < NUM_HW_SENSOR_TASKS; i++) {
    if (xSemaphoreTake(s_stop_sem, pdMS_TO_TICKS(1000)) != pdTRUE) {
      ESP_LOGW(TAG, "Timeout esperando parada ordenada de tarea de sensor (%d/%d)",
               i + 1, NUM_HW_SENSOR_TASKS);
    }
  }

  imu_task_handle = NULL;
  adc_task_handle = NULL;
  s_tasks_active  = false;
  ESP_LOGI(TAG, "Tareas de sensores (IMU/ADC) detenidas");
}

static void on_system_state_change(system_state_t new_state) {
  /*
   * Los sensores (IMU/ADC, I2C) solo estan activos con BLE realmente
   * conectado. En RUNNING_ADVERTISING (estado base) y en
   * RUNNING_DISCONNECTED el unico periferico que tiene que seguir
   * funcionando es el radio BLE -- el resto se apaga. OTA y CALIBRATING
   * son la excepcion: no paran el muestreo (CALIBRATING necesita el IMU
   * encendido para medir el bias; OTA solo pausa el envio de paquetes,
   * ver app_task en main.c). CALIBRATING solo se entra desde
   * RUNNING_CONNECTED, donde los sensores ya estan arrancados.
   */
  if (new_state == SYS_STATE_RUNNING_CONNECTED) {
    sensor_manager_start();
  } else if (new_state != SYS_STATE_OTA && new_state != SYS_STATE_CALIBRATING) {
    sensor_manager_stop();
  }
}

bool sensor_manager_get_frame(
  sensor_frame_t *out
) {
  if (!out) {
    return false;
  }

  xSemaphoreTake(mutex, portMAX_DELAY);

  *out = frame;

  xSemaphoreGive(mutex);

  return true;
}
