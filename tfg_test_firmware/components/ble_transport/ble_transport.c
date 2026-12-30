#include "ble_transport.h"

#include "system_state.h"

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/queue.h"

#include "nvs_flash.h"

#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "host/ble_hs.h"
#include "host/ble_uuid.h"
#include "host/util/util.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

#include "esp_log.h"
#include <stdio.h>
#include <string.h>

static const char *TAG = "BLE";

/* UUIDs */
static const ble_uuid128_t SERVICE_UUID =
    BLE_UUID128_INIT(0xBC,0x9A,0x78,0x56,0x34,0x12,0x34,0x12,
                     0x34,0x12,0x34,0x12,0x78,0x56,0x34,0x12);

static const ble_uuid128_t CHR_SENSOR_UUID =
    BLE_UUID128_INIT(0xBD,0x9A,0x78,0x56,0x34,0x12,0x34,0x12,
                     0x34,0x12,0x34,0x12,0x78,0x56,0x34,0x12);

static const ble_uuid128_t CHR_CMD_UUID =
    BLE_UUID128_INIT(0xBE,0x9A,0x78,0x56,0x34,0x12,0x34,0x12,
                     0x34,0x12,0x34,0x12,0x78,0x56,0x34,0x12);

/* Estado */
static uint16_t s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
static uint16_t s_sensor_val_hdl = 0;
static bool s_notify_enabled = false;

#define BLE_CMD_MAX_HANDLERS 4
static ble_cmd_handler_t s_cmd_handlers[BLE_CMD_MAX_HANDLERS];
static int s_cmd_handler_count = 0;

#define TX_QUEUE_DEPTH 8

typedef struct {
  uint8_t data[BLE_PKT_MAX_SIZE];
  uint16_t len;
} ble_pkt_t;

static QueueHandle_t s_tx_queue = NULL;

static volatile uint32_t s_tx_sent    = 0;
static volatile uint32_t s_tx_dropped = 0;

/* "Plantilla" + ultimos 4 digitos hex de la MAC (p.ej. "Plantilla4CA6"),
 * para poder distinguir varias plantillas encendidas a la vez al
 * escanear BLE. Se rellena en on_sync(), que es cuando NimBLE ya tiene
 * una direccion de identidad asignada -- antes de eso (en das_ble_init)
 * todavia no existe ninguna direccion que leer. */
static char s_device_name[32] = "Plantilla";

/* Forward */
static void das_ble_advertise(void);
static int gap_event_cb(struct ble_gap_event *event, void *arg);

/* GATT */
static int sensor_chr_access(uint16_t conn_handle, uint16_t attr_handle,
                             struct ble_gatt_access_ctxt *ctxt, void *arg) {
  return 0;
}

static int cmd_chr_access(uint16_t conn_handle, uint16_t attr_handle,
                          struct ble_gatt_access_ctxt *ctxt, void *arg) {

  if (ctxt->op == BLE_GATT_ACCESS_OP_WRITE_CHR) {
    uint16_t len = OS_MBUF_PKTLEN(ctxt->om);
    if (len > BLE_PKT_MAX_SIZE) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;

    uint8_t buf[BLE_PKT_MAX_SIZE];
    uint16_t out_len;

    if (ble_hs_mbuf_to_flat(ctxt->om, buf, sizeof(buf), &out_len) != 0)
      return BLE_ATT_ERR_UNLIKELY;

    for (int i = 0; i < s_cmd_handler_count; i++) {
      if (s_cmd_handlers[i](buf, out_len)) break;
    }
  }

  return 0;
}

static const struct ble_gatt_svc_def s_gatt_svcs[] = {
  {
    .type = BLE_GATT_SVC_TYPE_PRIMARY,
    .uuid = &SERVICE_UUID.u,
    .characteristics = (struct ble_gatt_chr_def[]) {
      {
        .uuid       = &CHR_SENSOR_UUID.u,
        .flags      = BLE_GATT_CHR_F_NOTIFY,
        .val_handle = &s_sensor_val_hdl,
        .access_cb  = sensor_chr_access,
      },
      {
        .uuid      = &CHR_CMD_UUID.u,
        .flags     = BLE_GATT_CHR_F_WRITE | BLE_GATT_CHR_F_WRITE_NO_RSP,
        .access_cb = cmd_chr_access,
      },
      { 0 },
    },
  },
  { 0 },
};

/* Advertising */
static void das_ble_advertise(void) {
  struct ble_gap_adv_params adv_params = {0};
  adv_params.conn_mode = BLE_GAP_CONN_MODE_UND;
  adv_params.disc_mode = BLE_GAP_DISC_MODE_GEN;

  struct ble_hs_adv_fields fields = {0};
  fields.flags = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP;
  fields.name = (uint8_t *)s_device_name;
  fields.name_len = strlen(s_device_name);
  fields.name_is_complete = 1;

  ble_gap_adv_set_fields(&fields);

  int rc = ble_gap_adv_start(BLE_OWN_ADDR_PUBLIC, NULL, BLE_HS_FOREVER,
                             &adv_params, gap_event_cb, NULL);

  if (rc != 0) ESP_LOGE(TAG, "Adv error: %d", rc);
}

/* GAP events */
static int gap_event_cb(struct ble_gap_event *event, void *arg) {
  switch (event->type) {

    case BLE_GAP_EVENT_CONNECT:
      if (event->connect.status == 0) {
        ESP_LOGI(TAG, "Cliente conectado");
        s_conn_handle = event->connect.conn_handle;

        /* Handshake (MTU + parametros de conexion) en curso antes de dar
         * la conexion por completamente operativa. */
        system_state_set(SYS_STATE_RUNNING_CONNECTING);

        ble_att_set_preferred_mtu(247);
        ble_gattc_exchange_mtu(s_conn_handle, NULL, NULL);

        /*
         * Sin esto el central propone el intervalo (tipico: corto,
         * pensado para apps interactivas) y el periferico lo acepta
         * sin mas -- gasta radio de sobra. Se pide un intervalo acorde
         * al ritmo real de datos (~50Hz = 20ms): itvl en unidades de
         * 1.25ms -> 16*1.25=20ms min, 24*1.25=30ms max. latency=0
         * porque se esta transmitiendo continuamente (un latency>0
         * dejaria que el central se salte eventos, metiendo jitter).
         * supervision_timeout en unidades de 10ms (400*10=4000ms), con
         * margen de sobra sobre el minimo exigido por el spec
         * (>(1+latency)*itvl_max*2).
         */
        struct ble_gap_upd_params conn_params = {
          .itvl_min = 16,
          .itvl_max = 24,
          .latency = 0,
          .supervision_timeout = 400,
          .min_ce_len = 0,
          .max_ce_len = 0,
        };
        ble_gap_update_params(s_conn_handle, &conn_params);

        system_state_set(SYS_STATE_RUNNING_CONNECTED);

      } else {
        ESP_LOGW(TAG, "Fallo conexión");
        s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
        das_ble_advertise();
      }
      break;

    case BLE_GAP_EVENT_DISCONNECT:
      ESP_LOGI(TAG, "Cliente desconectado");

      s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
      s_notify_enabled = false;

      /* Perdio el enlace pero sigue muestreando -- distinto del estado
       * inicial de "anunciando, nunca conectado" que ve RUNNING_ADVERTISING. */
      system_state_set(SYS_STATE_RUNNING_DISCONNECTED);

      das_ble_advertise();
      break;

    case BLE_GAP_EVENT_SUBSCRIBE:
      if (event->subscribe.attr_handle == s_sensor_val_hdl) {
        s_notify_enabled = event->subscribe.cur_notify;
        ESP_LOGI(TAG, "Notify %s", s_notify_enabled ? "ON" : "OFF");
      }
      break;

    default:
      break;
  }
  return 0;
}

/* NimBLE */
static void on_reset(int reason) {
  s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
}

/* ble_hs_id_copy_addr devuelve addr_val en orden little-endian (addr_val[0]
 * es el octeto menos significativo); los ultimos 4 digitos "humanos" de la
 * MAC (p.ej. los "4C:A6" finales de 68:b6:b3:3e:4c:a6) son por tanto
 * addr_val[1] seguido de addr_val[0]. */
static void build_device_name(void) {
  uint8_t addr_val[6] = {0};

  if (ble_hs_id_copy_addr(BLE_ADDR_PUBLIC, addr_val, NULL) != 0) {
    ESP_LOGW(TAG, "No se pudo leer la direccion BLE, uso nombre generico");
    return;
  }

  snprintf(s_device_name, sizeof(s_device_name), "Plantilla%02X%02X",
           addr_val[1], addr_val[0]);
}

static void on_sync(void) {
  ble_hs_util_ensure_addr(0);
  build_device_name();
  ble_svc_gap_device_name_set(s_device_name);
  das_ble_advertise();
}

static void nimble_host_task(void *arg) {
  nimble_port_run();
  nimble_port_freertos_deinit();
}

/* TX task */
static void ble_tx_task(void *arg) {
  ble_pkt_t pkt;

  while (1) {
    if (xQueueReceive(s_tx_queue, &pkt, portMAX_DELAY) != pdTRUE) continue;
    if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE) continue;
    if (!s_notify_enabled) continue;

    struct os_mbuf *om = ble_hs_mbuf_from_flat(pkt.data, pkt.len);
    if (!om) continue;

    ble_gatts_notify_custom(s_conn_handle, s_sensor_val_hdl, om);

    /*
     * Sin delay artificial aqui: el productor (app_task) ya esta
     * dirigido por eventos a ~50Hz (20ms), mas lento que el antiguo
     * cap fijo de 15ms -- esta task se queda bloqueada en
     * xQueueReceive esperando el siguiente paquete real.
     */
  }
}

/* API */
esp_err_t das_ble_init(void) {

  esp_err_t err = nvs_flash_init();
  if (err == ESP_ERR_NVS_NO_FREE_PAGES || err == ESP_ERR_NVS_NEW_VERSION_FOUND) {
    nvs_flash_erase();
    err = nvs_flash_init();
  }
  if (err != ESP_OK) return err;

  s_tx_queue = xQueueCreate(TX_QUEUE_DEPTH, sizeof(ble_pkt_t));
  if (!s_tx_queue) return ESP_ERR_NO_MEM;

  nimble_port_init();

  ble_hs_cfg.reset_cb = on_reset;
  ble_hs_cfg.sync_cb  = on_sync;
  ble_hs_cfg.store_status_cb = ble_store_util_status_rr;

  ble_svc_gap_init();
  ble_svc_gatt_init();
  /* Nombre definitivo (con la MAC real) se fija en on_sync(), una vez
   * NimBLE tiene direccion de identidad; esto es solo el valor por
   * defecto mientras tanto. */
  ble_svc_gap_device_name_set(s_device_name);

  ble_gatts_count_cfg(s_gatt_svcs);
  ble_gatts_add_svcs(s_gatt_svcs);

  nimble_port_freertos_init(nimble_host_task);

  xTaskCreate(ble_tx_task, "ble_tx", 4096, NULL, 5, NULL);

  return ESP_OK;
}

bool das_ble_notify(const uint8_t *data, uint16_t len) {
  if (!data || len == 0 || len > BLE_PKT_MAX_SIZE) return false;

  ble_pkt_t pkt;
  pkt.len = len;
  memcpy(pkt.data, data, len);

  /*
   * Sin espera (timeout 0): a la cadencia fija de 120Hz del despachador
   * de paquetes, bloquear aqui aunque sea 1 tick le haria perder su propio
   * ritmo. Si la cola esta llena simplemente se descarta este paquete --
   * contabilizado para poder comparar frecuencia real vs teorica (ver
   * das_ble_get_tx_stats).
   */
  if (xQueueSend(s_tx_queue, &pkt, 0) != pdTRUE) {
    s_tx_dropped++;
    return false;
  }

  s_tx_sent++;
  return true;
}

ble_tx_stats_t das_ble_get_tx_stats(void) {
  ble_tx_stats_t stats = {
    .sent    = s_tx_sent,
    .dropped = s_tx_dropped,
  };
  return stats;
}

bool das_ble_register_cmd_handler(ble_cmd_handler_t handler) {
  if (!handler || s_cmd_handler_count >= BLE_CMD_MAX_HANDLERS) {
    return false;
  }
  s_cmd_handlers[s_cmd_handler_count++] = handler;
  return true;
}

bool das_ble_is_connected(void) {
  return s_conn_handle != BLE_HS_CONN_HANDLE_NONE;
}