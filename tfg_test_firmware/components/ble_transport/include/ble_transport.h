#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "esp_err.h"

#define BLE_PKT_MAX_SIZE   244

typedef void (*ble_cmd_handler_t)(const uint8_t *data, uint16_t len);

/**
 * Contadores de la cola de envio BLE (ver das_ble_notify). `dropped` cuenta
 * los paquetes descartados por cola llena desde el ultimo reset del
 * contador en firmware (no se resetea solo) -- quien lee esto decide la
 * ventana de medida restando dos lecturas sucesivas.
 */
typedef struct {
  uint32_t sent;     /**< encolados con éxito */
  uint32_t dropped;  /**< descartados por cola llena */
} ble_tx_stats_t;

esp_err_t das_ble_init(void);

/**
 * Encola un paquete para enviar por notificacion BLE. NO bloquea: si la
 * cola (acotada, ver TX_QUEUE_DEPTH) esta llena, descarta el paquete y
 * devuelve false de inmediato -- a 120Hz no se puede permitir que el
 * despachador se quede esperando sitio en la cola, perderia su propia
 * cadencia. La perdida ocasional de una muestra no es relevante dada la
 * frecuencia de muestreo (ver documentacion/
 * especificacion_tecnica_decisiones_diseno.md).
 */
bool das_ble_notify(const uint8_t *data, uint16_t len);
void das_ble_set_cmd_handler(ble_cmd_handler_t handler);
bool das_ble_is_connected(void);
ble_tx_stats_t das_ble_get_tx_stats(void);
