# Especificación técnica y decisiones de diseño

> **Propósito de este documento.** Recoge, para cada decisión de diseño de la reconstrucción completa del TFG, (a) qué se decidió, (b) por qué, (c) qué limitación técnica real forzó esa decisión y (d) qué workaround se adoptó en consecuencia. Es la base directa para los apartados de metodología y decisiones de diseño de la memoria — cada entrada está pensada para poder trasladarse casi literalmente.
>
> Las decisiones aquí marcadas como **DECIDIDO** han sido confirmadas explícitamente por el autor del TFG. Las marcadas como **PROPUESTA — pendiente de aprobación** son propuestas mías a la espera de confirmación explícita antes de implementarse; no se debe asumir que son definitivas. El diseño físico de la PCB queda fuera de este documento: se fabrica en laboratorio por el autor y no es una decisión que me corresponda.

Última actualización: 19 dic 2025, tras la ronda de respuestas a las dudas de arranque de la reconstrucción "desde 0".

---

## 1. Frecuencia de datos — **DECIDIDO**

**Decisión.** El requisito de 120Hz (mínimo 100Hz) es la **tasa de paquete BLE**, no la tasa de refresco individual de cada uno de los 16 canales analógicos. El sistema puede — y debe — enviar paquetes de contenido variable: un paquete completo (IMU + 16 canales) cuando hay dato ADC nuevo, y paquetes parciales (solo IMU) en los ticks intermedios en los que el ADC todavía no ha completado un nuevo ciclo.

**Motivo.** 100–120Hz es el orden de magnitud habitual en el estado del arte de análisis de pisada dinámica (dispositivos de referencia tipo loadsol muestrean en ese rango; ver `gold_standard_referencias.md`), y es la resolución temporal necesaria para no perder la fase de contacto/despegue del paso a velocidades de marcha normales.

**Limitación técnica real (por qué no se puede muestrear los 16 canales a 120Hz cada uno).** El ADS1115 tiene resolución fija de 16 bits — a diferencia de otros ADC, en este chip no existe un trade-off de "menos resolución a cambio de más velocidad". Su tasa de conversión máxima es 860 SPS. Cada lectura de canal en el driver actual (`ads1115_read_channel`, `components/drivers/ads1115.c`) implica: escribir registro de configuración → esperar el tiempo de conversión (2ms a 860SPS, tabla `DR_WAIT_MS`) → sondear por software el bit de "listo" → leer el registro de conversión. Son 3 transacciones I2C + 2ms fijos por canal. A 100kHz I2C (ver §2 de por qué no sube a 400kHz) y sin pin ALRT disponible (se dejó explícitamente NC en el conector de 10 pines del ADS1115, ver PCB), el ciclo completo de refresco de los 16 canales ronda realísticamente **20–35Hz**, muy por debajo de 120Hz.

**Workaround adoptado.** Desacoplar la cadencia de envío BLE (fija, 120Hz) de la cadencia de refresco real de cada sensor:
- IMU (LSM9DS1): soporta ODR hasta ~952Hz por datasheet, así que subir su tarea de 50Hz (actual `vTaskDelay(20)` en `sensor_manager.c`) a 100–120Hz es trivial, no es el cuello de botella.
- ADC (16 canales): se refresca a su ritmo real (~20–35Hz). Entre refrescos, el paquete repite el último valor conocido de cada canal (igual que ya hace hoy el IMU respecto al resto del sistema).

**Pendiente de implementar (no decisión de diseño libre, sino traducción directa de lo anterior a código — se detallará el formato exacto de paquete antes de tocar `packet_builder.c`/`packet_decoder.dart` para que el autor lo revise):** una tarea de despacho periódica a 120Hz que decide, en cada tick, si hay dato ADC nuevo desde el último envío y construye paquete completo o paquete solo-IMU en consecuencia.

### 1.1 Velocidad del bus I2C — **DECIDIDO, se mantiene en 100kHz**

Subir a 400kHz (Fast Mode) habría sido la palanca de velocidad más directa, pero exige recalcular y, en general, cambiar las resistencias pull-up del bus I2C — un cambio de hardware en la PCB. Se descarta explícitamente: el objetivo es minimizar el espacio y el número de componentes de la placa, no maximizar la tasa de muestreo del ADC a costa de hardware adicional. El 100kHz actual se mantiene sin cambios.

---

## 2. Acondicionamiento de señal y filtrado — **DECIDIDO**

**Decisión.** No existe circuito de acondicionamiento analógico en la PCB (sin filtros RC, sin amplificadores operacionales). Todo el filtrado digital (mediana, paso bajo, fusión de IMU, etc. — ver `filtrado_senal_sensores.md`) vive **exclusivamente en la aplicación Flutter**. El firmware del ESP32-S3 manda datos 100% RAW, sin ningún procesamiento más allá de la lectura del sensor.

**Motivo (tal y como lo ha razonado el autor):**
1. Iterar sobre la app Flutter es mucho más rápido que iterar sobre el firmware del ESP32-S3 (no hace falta recompilar/flashear).
2. Descargar al máximo la CPU del ESP32-S3, coherente con el objetivo de bajo consumo.
3. Mantener los datos RAW disponibles para poder conectarlos a futuro a un LLM o a distintos endpoints, cada uno con su propio criterio de filtrado, en vez de comprometerse a un único filtrado fijo aguas arriba que luego habría que deshacer o duplicar en cada punto de la cadena.

**Precedente dentro del propio proyecto.** Esta decisión extiende una ya documentada en la memoria (`03_MetodologíaPlanificación.tex`, línea 35): el firmware ya transmite RAW y toda la conversión de unidades vive en la app, precisamente porque un error de calibración (fondo de escala FSR asumido en 100kg frente a los 1–10kg reales) fue difícil de diagnosticar cuando el dato ya llegaba convertido desde el propio dispositivo. El mismo argumento aplica, ahora, al filtrado.

---

## 3. Conectividad BLE — **DECIDIDO**

- Pila NimBLE (BLE de bajo consumo), sin WiFi. Ya es así en `ble_transport.c`.
- El ESP32-S3 actúa como **periférico/GATT-server**: anuncia y espera, no "busca" dispositivos (quien busca y conecta es el móvil, como central). Esto afecta a la nomenclatura de la máquina de estados (§5).
- **La comunicación es bidireccional**: además de sensores → móvil, el móvil debe poder mandar actualizaciones OTA al ESP32-S3 (ya existe `ota_manager.c` en firmware y `ota_screen.dart` en la app — se mantiene, no se reconstruye desde 0).

---

## 4. Gestión energética

### 4.1 Apagar un core — **DESCARTADO, decisión cerrada**

Se descarta `CONFIG_FREERTOS_UNICORE`. Forzar NimBLE y todas las tareas de sensores a un único core es incompatible con el riesgo que el autor quiere evitar justo cuando la tasa de paquete (120Hz) es la más exigente del sistema. Se considera que el DFS + light-sleep ya implementado (`esp_pm_configure`, `max_freq_mhz=160`, `min_freq_mhz=80`, `light_sleep_enable=true`, en `main.c`) es la base suficiente por ahora.

### 4.2 Líneas adicionales de ahorro de energía — **PROPUESTA, pendiente de aprobación**

Investigadas a petición explícita del autor, ninguna implementada todavía. Todas son configuración de software/firmware, sin cambios de hardware en la PCB. Fuentes: documentación oficial de Espressif ([Power Management](https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-reference/system/power_management.html), [BLE connection](https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-guides/ble/get-started/ble-connection.html), [ESP Low Power Introduction](https://docs.espressif.com/projects/esp-techpedia/en/latest/esp-friends/advanced-development/performance/lowpower/lowpower-fundamental.html), [Current Consumption Measurement](https://docs.espressif.com/projects/esp-idf/en/v5.4.3/esp32s3/api-guides/current-consumption-measurement-modules.html)).

1. **Bajar `min_freq_mhz` por debajo de 80MHz (p. ej. 40MHz).** El consumo activo escala aprox. con la frecuencia de CPU en los huecos entre tareas; el pico de 160MHz sigue disponible vía lock `ESP_PM_CPU_FREQ_MAX` cuando I2C/NimBLE lo piden. Riesgo bajo pero no nulo: Espressif avisa que el cambio dinámico de frecuencia añade latencia de interrupción, relevante si NimBLE tiene ventanas de respuesta estrechas — habría que validarlo con una prueba de estabilidad BLE a 120Hz antes de darlo por bueno, no asumirlo.
2. **Parámetros de conexión BLE (connection interval / peripheral latency) distintos por estado.** Durante una sesión activa (`RUNNING_CONNECTED`) no hay margen: 100–120 paquetes/s ya exige intervalo corto (~7.5–10ms) y latency≈0, que es la config más "cara" en consumo del radio. El ahorro real solo aplica en los estados sin necesidad de dato alto (`IDLE`, `RUNNING_DISCONNECTED`): renegociar ahí a intervalo largo + latency alta.
3. **Deep sleep real en `IDLE`** (en vez de solo el light-sleep automático actual). Cifras oficiales: light-sleep ~240µA frente a deep-sleep ~7µA (mediciones de terceros dan rangos algo mayores, pero la diferencia de más de un orden de magnitud se mantiene). Compromiso: deep sleep resetea la mayoría de periféricos (solo persiste RTC memory), así que hay que re-inicializar I2C/IMU/ADS1115/NimBLE al despertar, con la latencia de reconexión BLE que eso implica — solo tiene sentido para paradas largas entre sesiones, no entre paquetes. Requiere decidir la fuente de despertar (timer RTC, o un botón físico si lo hay en la PCB).
4. **Apagar periféricos no usados** (USB-Serial-JTAG fuera de depuración, confirmar que el ADC interno propio del ESP32-S3 — distinto de los ADS1115 externos — está deshabilitado). Ahorro marginal pero sin coste ni riesgo.

Pendiente de decidir con el autor cuáles de estas cuatro se aprueban antes de tocar `main.c`/`sensor_manager.c`.

---

## 5. Máquina de estados — **PROPUESTA, pendiente de aprobación**

**Estado actual en código** (`system_state.h`): `INIT, IDLE, RUNNING, CONNECTED, OTA, ERROR`, con un mecanismo de mutex + callbacks (`system_state_register_cb`) que ya dispara una notificación en cada transición.

**Lo pedido por el autor:** estados explícitos de reposo, ejecución, búsqueda/anuncio BLE, conexión BLE, conectado y enviando, desconectado-pero-funcionando, error — y confirma que "ejecución" (muestreo activo) es conceptualmente independiente del estado del enlace BLE.

**Propuesta concreta** (un único enum, para reutilizar el mecanismo de callback ya existente sin tener que mantener dos variables de estado en paralelo):

```
SYS_STATE_INIT                    // arranque, como hoy
SYS_STATE_IDLE                    // reposo: sensores parados, BLE sin anunciar
SYS_STATE_RUNNING_ADVERTISING     // muestreando + anunciando BLE, esperando conexión
SYS_STATE_RUNNING_CONNECTING      // handshake BLE en curso (transición breve)
SYS_STATE_RUNNING_CONNECTED       // BLE conectado, enviando paquetes a 120Hz
SYS_STATE_RUNNING_DISCONNECTED    // perdió el enlace BLE; sigue muestreando y re-anunciando
SYS_STATE_OTA                     // recibiendo firmware nuevo (ya existente)
SYS_STATE_ERROR                   // ya existente
```

El prefijo `RUNNING_` en los cuatro estados centrales dice explícitamente que el muestreo de sensores está activo en todos ellos — es la forma de representar "ejecución" como condición compartida por todos los sub-estados de BLE sin crear una segunda variable de estado independiente.

**Pendiente de confirmación explícita del autor antes de tocar `system_state.c`/`.h`.**

---

## 6. Orquestación de tareas de sensores — **DECIDIDO**

La máquina de estados (`system_state`) controla el comportamiento global del sistema (cuándo se inicia, cuándo busca/anuncia BLE, cuándo recibe OTA, cuándo muestrea, etc.). `sensor_manager` se mantiene acoplado a ella exclusivamente para la gestión del ciclo de vida de sus propias tareas (IMU, ADC): al registrar un callback con `system_state_register_cb`, `sensor_manager` detecta cada transición y crea o destruye sus tareas en consecuencia (p. ej., al pasar de un estado `RUNNING_*` a `IDLE`, debe parar y destruir ordenadamente `imu_task`/`adc_task`; al volver a entrar en un estado `RUNNING_*`, las vuelve a crear). `sensor_manager` no gestiona ni conoce el resto del sistema (BLE, OTA) — solo reacciona a los cambios de estado para sus propios recursos.

---

## 7. Flujo de datos y fases de validación — **DECIDIDO**

Arquitectura general: ESP32-S3 (sensores) → BLE → app Flutter (punto medio de distribución) → desde ahí, a elección: plataforma cloud de la universidad, cualquier otro dispositivo, o solo visualización local en el propio móvil.

Fases de trabajo (orden de ejecución del proyecto, no capas de arquitectura):
1. **Recogida de datos crudos** — a través de la propia app (no se necesita un script Python de validación independiente; la app sirve de primer punto de recogida, simplificación respecto a la propuesta inicial).
2. **Graficado en Python** sobre el ordenador (Ubuntu 24.04), con pandas/matplotlib.
3. **Comparación contra gold standard** usando las métricas de `validacion_estadistica_metodologia.md` (Shapiro-Wilk, Pearson, Bland-Altman, ICC) — criterio de validez de los datos antes de seguir.
4. **Integración visual en la app** (lavado de cara del Flutter existente) una vez validados los datos.
5. **Envío a la plataforma cloud de la universidad** (ver §8) — gestión de la conexión únicamente, no de la plataforma en sí.

---

## 8. Plataforma cloud de la universidad — **DECIDIDO**

Todas las conexiones ya existentes en la app a la plataforma de la universidad se mantienen tal cual y se respetan sin modificar — incluido el broker MQTT actual (`mqtt_service.dart`: `wss://broker.emqx.io:8084/mqtt`, con el backend de la universidad almacenando en PostgreSQL y visualizando en Grafana, según la memoria ya existente). El resto de la aplicación (pantallas, arquitectura visual, estado) se puede rediseñar por completo. No gestiono la plataforma en sí (base de datos, Grafana, triggers de anomalías), solo la conexión/envío desde la app.

---

## 9. Explícitamente fuera de mi alcance

- **Diseño físico de la PCB** (layout, componentes, rutado): lo fabrica el autor en laboratorio. No tomo decisiones aquí.
- **Plataforma cloud de la universidad en sí** (base de datos, Grafana, lógica de triggers): solo gestiono la conexión desde la app, reutilizando lo ya existente.

---

## 10. Resumen de puntos pendientes de aprobación explícita

| # | Punto | Estado |
|---|-------|--------|
| 1 | Máquina de estados extendida (§5) | Propuesta enviada, pendiente de "sí" explícito |
| 2 | Arquitectura exacta de despacho de paquetes 120Hz (packet completo vs. solo-IMU) — formato de paquete y su reflejo en `packet_decoder.dart` | Pendiente de detallar y presentar |
| 3 | Líneas adicionales de ahorro energético (§4.2) — 4 opciones concretas | Propuesta enviada, pendiente de aprobación |
