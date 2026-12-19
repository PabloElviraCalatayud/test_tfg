# Especificación técnica y decisiones de diseño

> **Propósito de este documento.** Recoge, para cada decisión de diseño de la reconstrucción completa del TFG, (a) qué se decidió, (b) por qué, (c) qué limitación técnica real forzó esa decisión y (d) qué workaround se adoptó en consecuencia. Es la base directa para los apartados de metodología y decisiones de diseño de la memoria — cada entrada está pensada para poder trasladarse casi literalmente.
>
> Las decisiones aquí marcadas como **DECIDIDO** han sido confirmadas explícitamente por el autor del TFG. Las marcadas como **PROPUESTA — pendiente de aprobación** son propuestas mías a la espera de confirmación explícita antes de implementarse; no se debe asumir que son definitivas. El diseño físico de la PCB queda fuera de este documento: se fabrica en laboratorio por el autor y no es una decisión que me corresponda.

Última actualización: 19 dic 2026, tras la decisión Opción 1 vs. Opción 2 para el filtro de orientación/posición (§7).

---

## 1. Frecuencia de datos — **DECIDIDO**

**Decisión.** El requisito de 120Hz (mínimo 100Hz) es la **tasa de paquete BLE**, no la tasa de refresco individual de cada uno de los 16 canales analógicos.

**Motivo.** 100–120Hz es el orden de magnitud habitual en el estado del arte de análisis de pisada dinámica (dispositivos de referencia tipo loadsol muestrean en ese rango; ver `gold_standard_referencias.md`), y es la resolución temporal necesaria para no perder la fase de contacto/despegue del paso a velocidades de marcha normales.

**Limitación técnica real (por qué no se puede muestrear los 16 canales a 120Hz cada uno).** El ADS1115 tiene resolución fija de 16 bits — a diferencia de otros ADC, en este chip no existe un trade-off de "menos resolución a cambio de más velocidad". Su tasa de conversión máxima es 860 SPS. Cada lectura de canal en el driver actual (`ads1115_read_channel`, `components/drivers/ads1115.c`) implica: escribir registro de configuración → esperar el tiempo de conversión (2ms a 860SPS, tabla `DR_WAIT_MS`) → sondear por software el bit de "listo" → leer el registro de conversión. Son 3 transacciones I2C + 2ms fijos por canal. A 100kHz I2C (ver §2 de por qué no sube a 400kHz) y sin pin ALRT disponible (se dejó explícitamente NC en el conector de 10 pines del ADS1115, ver PCB), el ciclo completo de refresco de los 16 canales ronda realísticamente **20–35Hz**, muy por debajo de 120Hz.

**Workaround adoptado.** Desacoplar la cadencia de envío BLE (fija, 120Hz) de la cadencia de refresco real de cada sensor:
- IMU (LSM9DS1): soporta ODR hasta ~952Hz por datasheet, no es el cuello de botella.
- ADC (16 canales): se refresca a su ritmo real (~20–35Hz). Entre refrescos, el paquete repite el último valor conocido de cada canal (igual que ya hacía antes el IMU respecto al resto del sistema).

### 1.1 Formato del paquete BLE a 120Hz — **DECIDIDO E IMPLEMENTADO**

A diferencia de mi propuesta inicial (paquete variable: completo vs. solo-IMU), el autor especificó un diseño distinto, ya implementado en `packet_builder.c`/`.h`, `ble_transport.c`/`.h` y `packet_decoder.dart`:

- **El paquete se manda siempre completo y de longitud fija** (60 bytes, protocolo v3): evita mensajes entrecortados y no exige bajar la frecuencia de envío para "esperar" a que un bloque esté listo.
- **Cabecera con `fresh_mask`** (byte nuevo en el header: `type, version, fresh_mask, seq, ts_ms`): un bitmask que indica qué bloques (`PKT_FRESH_IMU`, `PKT_FRESH_ADC`) son datos realmente nuevos en ese paquete concreto, frente a los que repiten el último valor conocido. El receptor decide si "chequea" (procesa) cada bloque según este bitmask, en vez de inferirlo de la longitud del paquete.
- **Cola de envío BLE acotada, sin bloqueo**: `ble_transport.c` ya tenía una cola FreeRTOS de profundidad fija (`TX_QUEUE_DEPTH=8`); se cambió `das_ble_notify()` de un `xQueueSend` con timeout de 50ms a timeout 0 (no bloqueante) — a 120Hz, el despachador no puede permitirse esperar sitio en la cola sin perder su propio ritmo. Si la cola está llena, el paquete se descarta.
- **Telemetría de pérdida**: `ble_transport` cuenta paquetes enviados/descartados (`das_ble_get_tx_stats()`); `app_task` (main.c) reporta cada ~1s por log la frecuencia real conseguida frente a los 120Hz objetivo y el % de descarte, para poder decidir empíricamente si la pérdida es asumible o hay que ajustar la frecuencia, añadir más canales de lectura en paralelo, etc. — tal y como pidió el autor.
- **Despachador a ritmo fijo real**: `CONFIG_FREERTOS_HZ=100` en este proyecto (tick de 10ms) no permite expresar un periodo de ~8.33ms con `vTaskDelay`/`vTaskDelayUntil`. Se usa un `esp_timer` periódico (resolución de microsegundos, independiente del tick de FreeRTOS) que despierta `app_task` exactamente a 120Hz, en vez de subir el tick global de FreeRTOS (que afectaría a la resolución de todos los demás `vTaskDelay` del firmware).

**Importante — sin verificar con el toolchain real:** este sandbox no tiene instalado ESP-IDF (`idf.py`), así que estos cambios en C no se han podido compilar ni flashear para comprobarlos. Recomiendo correr `idf.py build` en tu entorno antes de flashear.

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

### 4.2 Líneas adicionales de ahorro de energía

Investigadas a petición explícita del autor. Fuentes: documentación oficial de Espressif ([Power Management](https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-reference/system/power_management.html), [BLE connection](https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-guides/ble/get-started/ble-connection.html), [ESP Low Power Introduction](https://docs.espressif.com/projects/esp-techpedia/en/latest/esp-friends/advanced-development/performance/lowpower/lowpower-fundamental.html), [Current Consumption Measurement](https://docs.espressif.com/projects/esp-idf/en/v5.4.3/esp32s3/api-guides/current-consumption-measurement-modules.html)).

**Aprobado e implementado:**

4. **Apagar periféricos no usados.** Confirmado por lectura del código: el ADC interno propio del ESP32-S3 (distinto de los ADS1115 externos) nunca se usa en el firmware, no hace falta tocar nada. Desactivada en `sdkconfig` la consola secundaria por USB-Serial-JTAG (`CONFIG_ESP_CONSOLE_SECONDARY_NONE=y` en vez de `CONFIG_ESP_CONSOLE_SECONDARY_USB_SERIAL_JTAG`) — la UART0 primaria ya basta para depuración, mantener el espejo por USB-Serial-JTAG solo mantenía el periférico activo sin necesidad. **No** se tocó `CONFIG_USJ_ENABLE_USB_SERIAL_JTAG` (el enable del driver a más bajo nivel): puede seguir haciendo falta para flashear/monitorizar por el puerto USB nativo del ESP32-S3 y no tengo forma de validarlo sin el hardware delante — si quieres que también se desactive dime cómo flasheas/monitorizas normalmente la placa.
5. **Sensores (IMU/ADC) apagados fuera de una conexión BLE activa.** No es solo "apagar lo no usado" en sentido estricto, sino una extensión del mismo principio: `sensor_manager` ahora arranca `imu_task`/`adc_task` únicamente al entrar en `RUNNING_CONNECTED` y las para en cualquier otro estado salvo `OTA` (ver §6) — mientras el dispositivo solo anuncia BLE o ha perdido la conexión, el único periférico activo es el radio BLE. No hace falta un estado `IDLE` separado para esto (ver §5): el gating ya es automático según si hay o no conexión real.

**Descartado — decisión cerrada:**

3. **Deep sleep.** Confirmado que corta por completo el radio/stack NimBLE (solo persiste RTC memory; al despertar hay que re-inicializar NimBLE y volver a anunciar/reconectar desde cero) — a diferencia del light-sleep automático ya implementado (`esp_pm_configure`, `light_sleep_enable=true`), que SÍ es compatible con NimBLE: es precisamente el mecanismo estándar de ahorro de BLE en ESP-IDF (el controlador BLE coordina sus ventanas de advertising/conexión con el "lock" de power management, entrando en light-sleep en los huecos entre eventos de radio sin salir del stack). Se descarta deep sleep porque no hay una fuente de despertar viable: un timer RTC/programado no sirve porque no se puede predecir cuándo el usuario retoma la marcha, y no existe ningún otro wake source (botón físico, GPIO de interrupción) en el diseño actual. El ahorro de energía durante los periodos sin conexión recae por tanto en light-sleep automático + el gating de sensores del punto 5 (que ya reduce sustancialmente la carga de CPU en esos periodos, haciendo que light-sleep se active más y más profundamente sin cambio de código adicional).

**Sin decidir todavía (no rechazadas, solo no abordadas):**

1. Bajar `min_freq_mhz` por debajo de 80MHz (p. ej. 40MHz) — riesgo bajo de latencia de interrupción adicional, a validar con una prueba de estabilidad BLE a 120Hz.
2. Parámetros de conexión BLE (connection interval/latency) distintos en `RUNNING_ADVERTISING`/`RUNNING_DISCONNECTED` vs. `RUNNING_CONNECTED` — sin margen de ahorro durante una sesión activa a 120Hz (ya exige intervalo corto y latency≈0), solo podría aplicar antes/después de una sesión; no toca durante la propia conexión de datos.

Dime si quieres que implemente alguna de estas dos o las dejamos aparcadas por ahora.

---

## 5. Máquina de estados — **DECIDIDO E IMPLEMENTADO** (revisado)

Tras valorar el enum inicial, el autor concluyó que un estado `IDLE` separado no tiene sentido: no existe ningún mecanismo (ni se va a construir uno) para que la app le pida al ESP32-S3 que entre en reposo, así que nunca se habría alcanzado en la práctica. **`RUNNING_ADVERTISING` es el estado base real del sistema** desde el arranque. Enum final, implementado en `system_state.c`/`.h`, `ble_transport.c` y `ota_manager.c`:

```
SYS_STATE_INIT                    // arranque
SYS_STATE_RUNNING_ADVERTISING     // estado base: anunciando BLE, sensores OFF
SYS_STATE_RUNNING_CONNECTING      // handshake BLE en curso (transición breve)
SYS_STATE_RUNNING_CONNECTED       // BLE conectado, sensores ON, enviando paquetes a 120Hz
SYS_STATE_RUNNING_DISCONNECTED    // perdió el enlace BLE, sensores OFF de nuevo
SYS_STATE_OTA                     // recibiendo firmware nuevo (ya existente)
SYS_STATE_ERROR                   // ya existente
```

Se retiró también `system_state_is_running()` (ya no tiene ningún uso tras este cambio, ver §6).

---

## 6. Orquestación de tareas de sensores — **DECIDIDO E IMPLEMENTADO** (revisado)

Cambio de criterio respecto a la primera versión: ya no basta con estar en "algún `RUNNING_*`" para que los sensores muestreen. **Los sensores (IMU/ADC, I2C) solo están activos con BLE realmente conectado** — mientras el sistema solo anuncia (`RUNNING_ADVERTISING`) o ha perdido la conexión (`RUNNING_DISCONNECTED`), el único periférico activo es el radio BLE, el resto se mantiene apagado. `sensor_manager` registra un callback con `system_state_register_cb`: crea `imu_task`/`adc_task` (`sensor_manager_start()`) solo al entrar en `RUNNING_CONNECTED`, y las destruye de forma ordenada (`sensor_manager_stop()`) al entrar en cualquier otro estado salvo `OTA`. "Ordenada" en la práctica: cada tarea comprueba un flag al principio de su propia iteración (nunca a mitad de una transacción I2C) y se auto-elimina (`vTaskDelete(NULL)`) señalizando un semáforo contador que `sensor_manager_stop()` espera antes de devolver el control — así nunca hay dos tareas pisándose en el mismo bus I2C ni una tarea muerta a medio escribir un registro del ADS1115. `console_task` queda fuera de este ciclo (no toca hardware, solo lee el frame compartido y hace log) y sigue siempre activa. `OTA` sigue siendo la única excepción que no para el muestreo (solo pausa el envío de paquetes, ver `app_task` en `main.c`).

---

## 7. Detección de inmovilidad y reseteo de error acumulado (ZUPT) — **DECIDIDO**

**La técnica que el autor describe tiene nombre: Zero Velocity Update (ZUPT).** Es la técnica estándar en sistemas de navegación inercial a pie (foot-mounted INS) para pedestrian dead-reckoning: detectar los instantes de velocidad cero del pie (fase de apoyo/stance) y usarlos para resetear el error acumulado por doble integración del acelerómetro/giroscopio, evitando que la deriva crezca sin límite durante la marcha. Referencia clásica: Foxlin, E. (2005), *"Pedestrian Tracking with Shoe-Mounted Inertial Sensors"*, IEEE Computer Graphics and Applications — el mismo planteamiento (sensores en el pie/calzado) que este TFG.

**Alcance final: Opción 1 (solo orientación) — Opción 2 (posición/desplazamiento) descartada.** El punto que quedaba abierto en este documento era qué calcula el futuro filtro integrador de la app: solo **orientación** (roll/pitch/yaw, autocorregida continuamente contra gravedad y campo magnético) frente a **posición/desplazamiento del pie** mediante doble integración del acelerómetro (dead-reckoning real, con parámetros de calibración por usuario del tipo `longitud_zancada = K·(a_max − a_min)^(1/4)`, Weinberg 2002). El autor ha decidido ir con la **Opción 1**, descartando la Opción 2 — incluida su variante refinada de 3 constantes K calibradas por el usuario a 3 velocidades (caminar / paso ligero / correr) — **por los siguientes motivos, en sus propias palabras:**

1. **Calibración no estable en el tiempo.** La Opción 2 exige al usuario una calibración por su parte que no es fija: si, por ejemplo, un atleta mejora su fitness, su constante K para correr queda desactualizada, y si el usuario no recalibra, las mediciones quedan invalidadas sin que esto sea evidente. Si esta recalibración debe repetirse con cierta frecuencia, el dispositivo se convierte "más en una tarea para el usuario que en una herramienta de utilidad".
2. **Riesgo de error del usuario al calibrar.** El propio usuario puede realizar mal las caminatas de calibración (distancia, ritmo, etc.), introduciendo un error silencioso en la constante K que luego se propaga a todas las métricas derivadas.

El autor fue explícito en que la decisión se toma **por estos dos motivos, no por los que yo había planteado** (ver más abajo). Nota de redacción: el autor consideró y descartó la Opción 2 — no la llegó a *validar* (probar con datos) antes de descartarla; se evaluó sobre el papel y se decidió no implementarla.

*Consideraciones de apoyo (secundarias, no la base de la decisión del autor):* el calendario del proyecto (entrega 31 dic, ventana de ~12 días en el momento de esta decisión) hacía arriesgada la Opción 2 en términos de alcance; además, validar la Opción 2 sin gold standard exige necesariamente caminatas reservadas como *held-out* para evitar circularidad (calibrar y validar con los mismos datos, ver Saeb et al. 2017, *GigaScience*), y el régimen de carrera (fase de vuelo, ausente al caminar) podría invalidar reutilizar la misma fórmula que para caminar. Referencias de apoyo citadas en la conversación: Öberg, Karsznia & Öberg (1993), *J Rehabil Res Dev* (variabilidad de parámetros de la marcha por altura/edad/sexo y dependencia con la velocidad); Weinberg (2002), Analog Devices AN-602 (K específica por persona).

**Consecuencia para el detector de inmovilidad (este §7):** con la Opción 1, no existen estados de velocidad/posición que "resetear" en sentido ZUPT clásico — la orientación (Mahony/Madgwick/EKF, ver propuesta pendiente de filtro de orientación) ya se autocorrige de forma continua contra gravedad y campo magnético, por lo que no acumula deriva sin límite. El detector de inmovilidad descrito abajo se mantiene igualmente útil, pero con un propósito más acotado: usar los instantes de reposo confirmado para **reestimar/corregir el bias del giroscopio** (en reposo real, cualquier lectura de velocidad angular no nula es bias puro, no movimiento) — una corrección complementaria a la que ya aplican internamente los filtros de orientación candidatos, no un reseteo de posición. Esta integración concreta se detallará en la propuesta de filtro de orientación, pendiente de presentar al autor.

**Propuesta concreta del detector (condición AND, tal y como la describe el autor) — B y C ya confirmados por el autor:**
1. **FSR:** varios sensores distribuidos por el pie (no solo talón o solo punta) por encima de un umbral de contacto, sostenido durante una ventana corta reciente (no un único paquete instantáneo) — para no depender de que dos sensores concretos coincidan en el mismo ciclo de refresco del ADC.
2. **IMU — DECIDIDO (punto B):** el criterio IMU se basa en el **giroscopio**, no en el acelerómetro, siguiendo la literatura ZUPT tal y como pide el autor ("siempre vamos a respetar la literatura como forma de justificar las decisiones"). Referencia: Skog, I., Handel, P., Nilsson, J.-O., Rantakokko, J. (2010), *"Zero-Velocity Detection—An Algorithm Evaluation"*, IEEE Transactions on Biomedical Engineering — compara los detectores ZUPT estándar y confirma que el umbral sobre la magnitud/energía de la velocidad angular del giroscopio (el detector "Angular Rate Energy") es más fiable que el acelerómetro para declarar velocidad cero, precisamente porque el acelerómetro en reposo nunca llega a "cero" (sigue viendo 1g de gravedad repartido según la orientación), mientras que un pie realmente parado sí debe dar una velocidad angular cercana a 0 en los 3 ejes. El acelerómetro se mantiene como señal de apoyo, no sustituto.
3. **Ventana — DECIDIDO (punto C):** ventana deslizante de 500ms–1s, confirmada por el autor como "más que suficiente". Valor concreto a implementar: 750ms (punto medio del rango), ajustable después con datos reales de `tools/plot_session.py`.
4. **Combinación:** las condiciones (1) y (2) deben cumplirse a la vez (AND), exactamente por el motivo que da el autor: un patrón de pisada plana (pies planos u otra patología) puede activar todos los FSR a la vez sin que el usuario esté parado, y ahí el giroscopio sigue mostrando el movimiento real de la marcha.
5. **Disparo manual:** además del automático, un comando BLE nuevo (mismo patrón que los comandos OTA en `CHR_CMD`) para que la app pueda forzar el reset bajo petición del usuario.

---

## 8. Flujo de datos y fases de validación — **DECIDIDO**

Arquitectura general: ESP32-S3 (sensores) → BLE → app Flutter (punto medio de distribución) → desde ahí, a elección: plataforma cloud de la universidad, cualquier otro dispositivo, o solo visualización local en el propio móvil.

Fases de trabajo (orden de ejecución del proyecto, no capas de arquitectura):
1. **Recogida de datos crudos** — a través de la propia app (no se necesita un script Python de validación independiente; la app sirve de primer punto de recogida, simplificación respecto a la propuesta inicial).
2. **Graficado en Python** sobre el ordenador (Ubuntu 24.04), con pandas/matplotlib.
3. **Comparación contra gold standard** usando las métricas de `validacion_estadistica_metodologia.md` (Shapiro-Wilk, Pearson, Bland-Altman, ICC) — criterio de validez de los datos antes de seguir.
4. **Integración visual en la app** (lavado de cara del Flutter existente) una vez validados los datos.
5. **Envío a la plataforma cloud de la universidad** (ver §9) — gestión de la conexión únicamente, no de la plataforma en sí.

---

## 9. Plataforma cloud de la universidad — **DECIDIDO**

Todas las conexiones ya existentes en la app a la plataforma de la universidad se mantienen tal cual y se respetan sin modificar — incluido el broker MQTT actual (`mqtt_service.dart`: `wss://broker.emqx.io:8084/mqtt`, con el backend de la universidad almacenando en PostgreSQL y visualizando en Grafana, según la memoria ya existente). El resto de la aplicación (pantallas, arquitectura visual, estado) se puede rediseñar por completo. No gestiono la plataforma en sí (base de datos, Grafana, triggers de anomalías), solo la conexión/envío desde la app.

---

## 10. Explícitamente fuera de mi alcance

- **Diseño físico de la PCB** (layout, componentes, rutado): lo fabrica el autor en laboratorio. No tomo decisiones aquí.
- **Plataforma cloud de la universidad en sí** (base de datos, Grafana, lógica de triggers): solo gestiono la conexión desde la app, reutilizando lo ya existente.

---

## 11. Resumen de puntos pendientes

| # | Punto | Estado |
|---|-------|--------|
| 1 | Ahorro energético adicional: bajar `min_freq_mhz`, parámetros de conexión BLE por estado (§4.2) | Sin decidir — no rechazadas, solo no abordadas todavía |
| 2 | Elección del filtro de orientación (Mahony / Madgwick / Kalman-EKF) para la Opción 1 (§7), y cómo se integra ahí la corrección de bias de giroscopio por inmovilidad | Pendiente de proponer al autor — todavía no planteado |
| 3 | Verificación de compilación real (`idf.py build`) | No se ha podido hacer: este sandbox no tiene el toolchain de ESP-IDF instalado |

Resueltos en esta ronda: eliminación de `SYS_STATE_IDLE` (§5), gating de sensores a `RUNNING_CONNECTED` (§6), descarte de deep sleep (§4.2), decisión Opción 1 vs. Opción 2 para el filtro de orientación/posición (§7).
