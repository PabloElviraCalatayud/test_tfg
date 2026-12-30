idf_component_register(
  SRCS "calibration_manager.c"
  INCLUDE_DIRS "include"
  REQUIRES
    system_state
    ble_transport
    packet_builder
    log
)
