#pragma once

#include <stdbool.h>

/*
 * No existe un estado de reposo/IDLE separado: RUNNING_ADVERTISING ES el
 * estado base del sistema (BLE siempre anunciando). El muestreo de
 * sensores (IMU/ADC) solo esta activo en RUNNING_CONNECTED -- mientras
 * solo se anuncia o se ha perdido la conexion, el unico periferico activo
 * es el radio BLE; el resto se mantiene apagado (ver sensor_manager.c,
 * on_system_state_change, y documentacion/
 * especificacion_tecnica_decisiones_diseno.md).
 */
typedef enum {
  SYS_STATE_INIT,                 /* arranque                                    */
  SYS_STATE_RUNNING_ADVERTISING,  /* estado base: anunciando BLE, sensores OFF   */
  SYS_STATE_RUNNING_CONNECTING,   /* handshake BLE en curso (transicion breve)   */
  SYS_STATE_RUNNING_CONNECTED,    /* BLE conectado, sensores ON, enviando datos  */
  SYS_STATE_RUNNING_DISCONNECTED, /* perdio el enlace BLE, sensores OFF de nuevo */
  SYS_STATE_CALIBRATING,          /* calibracion de bias de IMU, sensores ON --
                                      ver documentacion/
                                      especificacion_tecnica_decisiones_diseno.md
                                      §7; disparo/logica de entrada-salida
                                      todavia pendiente de cerrar con el autor  */
  SYS_STATE_OTA,                  /* recibiendo firmware nuevo                   */
  SYS_STATE_ERROR
} system_state_t;

typedef void (*sys_state_cb_t)(system_state_t);

void system_state_init(void);
system_state_t system_state_get(void);
void system_state_set(system_state_t state);
bool system_state_register_cb(sys_state_cb_t cb);