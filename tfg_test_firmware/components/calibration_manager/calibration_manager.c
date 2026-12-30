#include "calibration_manager.h"
#include "ble_transport.h"
#include "packet_builder.h"
#include "system_state.h"

#include "esp_log.h"

static const char *TAG = "CAL_MGR";

static void send_ack(uint8_t cmd, uint8_t status) {
  uint8_t buf[PKT_ACK_SIZE];
  size_t  len;

  if (packet_build_ack(cmd, status, buf, &len)) {
    das_ble_notify(buf, (uint16_t)len);
  }
}

/*
 * A diferencia de OTA_CMD_* (que arranca una tarea con su propia cola,
 * ver ota_manager.c), esta transicion de estado es segura de llamar
 * aqui mismo, en el contexto de la propia escritura BLE: ni entrar ni
 * salir de CALIBRATING para o arranca tareas de sensores de verdad
 * (sensor_manager.c las deja activas en todo momento entre
 * RUNNING_CONNECTED y CALIBRATING), asi que system_state_set() no
 * bloquea en este caso concreto.
 */
static bool calibration_ble_cmd_handler(const uint8_t *data, uint16_t len) {
  if (!data || len == 0) return false;

  switch (data[0]) {

    case CAL_CMD_START:
      if (system_state_get() != SYS_STATE_RUNNING_CONNECTED) {
        ESP_LOGW(TAG, "CAL_CMD_START ignorado: no esta en RUNNING_CONNECTED");
        send_ack(CAL_CMD_START, CAL_STATUS_ERR);
        return true;
      }
      system_state_set(SYS_STATE_CALIBRATING);
      send_ack(CAL_CMD_START, CAL_STATUS_OK);
      return true;

    case CAL_CMD_END:
      if (system_state_get() != SYS_STATE_CALIBRATING) {
        ESP_LOGW(TAG, "CAL_CMD_END ignorado: no esta en CALIBRATING");
        send_ack(CAL_CMD_END, CAL_STATUS_ERR);
        return true;
      }
      system_state_set(SYS_STATE_RUNNING_CONNECTED);
      send_ack(CAL_CMD_END, CAL_STATUS_OK);
      return true;

    default:
      return false; /* no es un opcode de calibracion, que lo pruebe otro handler */
  }
}

esp_err_t calibration_manager_init(void) {
  das_ble_register_cmd_handler(calibration_ble_cmd_handler);
  ESP_LOGI(TAG, "Calibration manager inicializado");
  return ESP_OK;
}
