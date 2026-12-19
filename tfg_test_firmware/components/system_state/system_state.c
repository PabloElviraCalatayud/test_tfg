#include "system_state.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "esp_log.h"

static const char *TAG = "SYS_STATE";

#define MAX_CALLBACKS 8

static system_state_t    s_state    = SYS_STATE_INIT;
static SemaphoreHandle_t s_mutex    = NULL;
static sys_state_cb_t    s_cbs[MAX_CALLBACKS];
static int               s_cb_count = 0;

static const char *state_name(system_state_t s) {
  switch (s) {
    case SYS_STATE_INIT:                 return "INIT";
    case SYS_STATE_IDLE:                  return "IDLE";
    case SYS_STATE_RUNNING_ADVERTISING:   return "RUNNING_ADVERTISING";
    case SYS_STATE_RUNNING_CONNECTING:    return "RUNNING_CONNECTING";
    case SYS_STATE_RUNNING_CONNECTED:     return "RUNNING_CONNECTED";
    case SYS_STATE_RUNNING_DISCONNECTED:  return "RUNNING_DISCONNECTED";
    case SYS_STATE_OTA:                   return "OTA";
    case SYS_STATE_ERROR:                 return "ERROR";
    default:                              return "UNKNOWN";
  }
}

bool system_state_is_running(system_state_t s) {
  switch (s) {
    case SYS_STATE_RUNNING_ADVERTISING:
    case SYS_STATE_RUNNING_CONNECTING:
    case SYS_STATE_RUNNING_CONNECTED:
    case SYS_STATE_RUNNING_DISCONNECTED:
      return true;
    default:
      return false;
  }
}

void system_state_init(void) {
  s_mutex = xSemaphoreCreateMutex();
  configASSERT(s_mutex);
  s_state    = SYS_STATE_INIT;
  s_cb_count = 0;
  ESP_LOGI(TAG, "Initialized");
}

system_state_t system_state_get(void) {
  xSemaphoreTake(s_mutex, portMAX_DELAY);
  system_state_t st = s_state;
  xSemaphoreGive(s_mutex);
  return st;
}

void system_state_set(system_state_t state) {
  xSemaphoreTake(s_mutex, portMAX_DELAY);

  if (s_state == state) {
    xSemaphoreGive(s_mutex);
    return;
  }

  ESP_LOGI(TAG, "Transition: %s → %s", state_name(s_state), state_name(state));
  s_state = state;
  xSemaphoreGive(s_mutex);

  for (int i = 0; i < s_cb_count; i++) {
    s_cbs[i](state);
  }
}

bool system_state_register_cb(sys_state_cb_t cb) {
  if (!cb || s_cb_count >= MAX_CALLBACKS) {
    return false;
  }
  s_cbs[s_cb_count++] = cb;
  return true;
}