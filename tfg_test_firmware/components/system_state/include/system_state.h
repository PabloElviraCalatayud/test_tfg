#pragma once

#include <stdbool.h>

/*
 * El prefijo RUNNING_ en los cuatro estados centrales indica que el
 * muestreo de sensores esta activo en todos ellos -- es la forma de
 * representar "ejecucion" como condicion compartida por los distintos
 * sub-estados del enlace BLE sin mantener una segunda variable de estado
 * en paralelo. Ver documentacion/especificacion_tecnica_decisiones_diseno.md
 * para el razonamiento completo.
 */
typedef enum {
  SYS_STATE_INIT,                 /* arranque                                    */
  SYS_STATE_IDLE,                 /* reposo: sensores parados, BLE sin anunciar  */
  SYS_STATE_RUNNING_ADVERTISING,  /* muestreando, anunciando BLE, sin conexion   */
  SYS_STATE_RUNNING_CONNECTING,   /* handshake BLE en curso (transicion breve)   */
  SYS_STATE_RUNNING_CONNECTED,    /* BLE conectado, enviando paquetes            */
  SYS_STATE_RUNNING_DISCONNECTED, /* perdio el enlace BLE; sigue muestreando     */
  SYS_STATE_OTA,                  /* recibiendo firmware nuevo                   */
  SYS_STATE_ERROR
} system_state_t;

/** true para cualquiera de los 4 sub-estados RUNNING_* (muestreo activo). */
bool system_state_is_running(system_state_t s);

typedef void (*sys_state_cb_t)(system_state_t);

void system_state_init(void);
system_state_t system_state_get(void);
void system_state_set(system_state_t state);
bool system_state_register_cb(sys_state_cb_t cb);