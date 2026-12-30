#pragma once
#include "esp_err.h"

/*
 * Comandos BLE de calibracion (CHR_CMD, mismo canal que OTA_CMD_*, rango
 * de opcode separado para no colisionar -- ver ble_transport.h). El
 * calculo del bias en si (promediar el giroscopio durante la ventana de
 * quietud) vive en la app: el firmware solo mueve la maquina de estados
 * para que sensor_manager mantenga los sensores encendidos y app_task
 * siga enviando el stream crudo de IMU mientras dura (ver
 * documentacion/especificacion_tecnica_decisiones_diseno.md §7.2).
 */
#define CAL_CMD_START  0x20  /* RUNNING_CONNECTED -> CALIBRATING */
#define CAL_CMD_END    0x21  /* CALIBRATING -> RUNNING_CONNECTED */

#define CAL_STATUS_OK  0x00
#define CAL_STATUS_ERR 0x01

esp_err_t calibration_manager_init(void);
