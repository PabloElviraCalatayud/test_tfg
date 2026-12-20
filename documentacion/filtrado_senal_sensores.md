# Filtrado y acondicionamiento de señal — lectura para decidir si hace falta

Documento de lectura (diciembre 2026), no una recomendación de implementar
nada todavía. Sirve para que decidas tú, con contexto real, si el proyecto
necesita algún tipo de filtrado antes de seguir.

## 0. Estado real del firmware ahora mismo

Comprobado directamente en el código, no asumido: **no hay ningún filtrado
en ningún punto de la cadena.**

- `ads1115.c` / `sensor_manager.c`: cada FSR y cada termistor se lee con
  una única conversión del ADS1115 (860 SPS, `ADS1115_DR_860SPS`), y ese
  valor RAW de 16 bits se copia directo al paquete BLE. El bucle de lectura
  (`adc_task`) se repite cada 200 ms (~5 Hz por canal) — no hay media
  móvil, mediana, ni ningún `float acc +=` acumulador en todo el archivo.
- `imu_driver.c` / `sensor_manager.c`: el acelerómetro, giróscopo y
  magnetómetro del LSM9DS1 se leen a 20 ms (50 Hz) y se copian igual de
  crudos al paquete. No hay fusión de sensores en el firmware — si `roll`/
  `pitch`/`yaw` se calculan en algún sitio, es en la app, a partir de estos
  mismos valores RAW sin filtrar.
- Las constantes de calibración ya existentes (`sensor_calibration.dart`:
  NTC Beta=3950, R0=10kΩ, Vref=3.3V; FSR fondo de escala 10 kg) se aplican
  sobre el valor RAW tal cual llega, sin ningún paso intermedio.

## 1. FSR (12 canales, vía ADS1115)

**Qué ruido/artefactos son característicos de un FSR de bajo coste:**
histéresis mecánica (el sensor no vuelve exactamente al mismo valor tras
una carga-descarga), sensibilidad a la superficie/área de contacto real
(un FSR no mide presión pura, mide fuerza sobre el área que realmente
toca el actuador), cuantización del ADC, y en el caso de este proyecto —
un sensor sobre un pie en movimiento, no un sensor estático — **artefactos
de movimiento correlacionados con la propia marcha**: un estudio sobre un
wearable de marcha propone un filtro notch *adaptativo* precisamente
porque la frecuencia del artefacto sigue al ritmo de la zancada, por lo que
un filtro de frecuencia fija no sirve igual de bien en todas las cadencias
([frontiersin.org/felec.2024.1503424](https://www.frontiersin.org/journals/electronics/articles/10.3389/felec.2024.1503424/pdf)).
Un trabajo con prótesis también señala que variaciones de fuerza mínimas
por movimientos involuntarios de la extremidad pueden disparar activaciones
no deseadas en sistemas basados en FSR — el problema no es solo "ruido
eléctrico", es que el propio sensor reacciona a cosas que no son presión
plantar intencional.

**Qué se usa habitualmente:** el patrón más citado es **mediana (para
rechazar picos aislados) seguida de un paso de media móvil o paso bajo**.
Un trabajo de piel robótica con 22 FSR FlexiForce aplica exactamente esto
— mediana + paso bajo sobre la señal ya tarada, publicando el resultado a
100 Hz — aunque es piel de robot, no un wearable
([eprints.gla.ac.uk/391410](https://eprints.gla.ac.uk/391410/1/391410.pdf)).

**El trade-off real para este proyecto:** cualquiera de estos filtros
añade latencia (la mediana necesita una ventana de N muestras antes de
poder dar una salida) y coste de cómputo — trivial en un ESP32-S3 a 5 Hz
por canal (muy por debajo de lo que satura un Cortex-M/Xtensa a cientos de
MHz), así que el coste de CPU no es una razón real para no hacerlo aquí.
Lo que sí hay que decidir es si el ruido observado *en la práctica* (no en
teoría) justifica la latencia añadida — y eso solo se sabe mirando datos
reales grabados con `tools/plot_session.py`, no a priori.

## 2. Termistores NTC (4 canales)

Aquí el propio sensor ya actúa como un filtro paso bajo natural: la
**constante de tiempo térmica** (el tiempo para alcanzar el 63.2% de un
salto de temperatura) suele estar entre 5 y 200 segundos según el
encapsulado — cualquier promediado o filtro digital que corra *más rápido*
que esa constante solo añade retraso, no información nueva
([Analog Devices, Thermistor Temperature Sensing System — Part 2](https://wcm-cce.cldnet.analog.com/media/en/analog-dialogue/volume-56/number-3/thermistor-temperature-sensing-system-part-2.pdf)).
TDK, en su nota de optimización de lectura de NTC, resume el punto
práctico: **promediar lecturas RAW del ADC es suficiente, pero aumenta el
tiempo de respuesta del sistema**
([TDK, NTC Thermistors Readout Optimization](https://www.tdk-electronics.tdk.com/download/3229236/813b1afa3fb473d7a434b927186744b2/ntc-thermistors-readout-optimization-an.pdf)).
Texas Instruments recomienda sobremuestreo + promediado específicamente
cuando el ADC tiene menos de 12 bits efectivos — el ADS1115 de este
proyecto ya trabaja a 16 bits, así que ese argumento concreto pesa menos
aquí que en un ADC de 10 bits
([TI, TMP61 application note](https://ti.com/document-viewer/lit/html/SBOU246/GUID-5BB97F5C-9D30-462F-A29D-B1A676F00D71)).

Hay un segundo efecto a vigilar, independiente del ruido: el
**autocalentamiento** (*self-heating*) — el propio NTC disipa calor por la
corriente de excitación del divisor, y el error que introduce depende de
la resistencia de polarización elegida. Un valor típico citado para NTC en
aire libre es ~0.06°C de error por autocalentamiento, pero crece si la
resistencia de polarización no está bien elegida para este NTC concreto
([TDK, misma nota](https://www.tdk-electronics.tdk.com/download/3229236/813b1afa3fb473d7a434b927186744b2/ntc-thermistors-readout-optimization-an.pdf)).
Esto no se arregla con software — es un diseño de circuito, no un filtro.

**Lectura práctica**: dado que la propia física del sensor ya filtra la
mayoría del ruido de alta frecuencia, un simple promediado de unas pocas
muestras (bien por debajo de la constante de tiempo térmica real de tus
NTC concretos) probablemente sea más que suficiente aquí — y casi seguro
*no* hace falta nada tan elaborado como lo que puede justificarse para los
FSR o la IMU.

## 3. IMU de 9 grados de libertad

El acelerómetro aporta ruido de alta frecuencia por vibración/impacto (el
talón golpeando el suelo, literalmente, es la señal que SÍ te interesa
captar — no es solo ruido a eliminar), el giróscopo tiene *bias* y deriva
(*drift*) que se acumula con el tiempo si se integra sin corregir, y el
magnetómetro es sensible a interferencia ferromagnética/eléctrica cercana
(en una plantilla, cerca de la propia electrónica). Para esto, lo estándar
en sistemas embebidos de bajo coste **no es filtrar cada eje por separado,
sino fusionar los tres sensores** en un único filtro de orientación:

- **Filtro complementario**: el más simple, un único parámetro de
  ajuste (la frecuencia de corte relativa entre acelerómetro y
  giróscopo). Barato de sobra para un ESP32-S3.
- **Mahony — DECIDIDO, se implementa.** Filtro complementario no lineal
  sobre SO(3)/cuaterniones con realimentación PI: el error entre el
  vector de referencia medido (gravedad vía acelerómetro, campo
  magnético vía magnetómetro) y el predicho por la orientación estimada
  se inyecta con una ganancia proporcional `Kp` sobre la velocidad
  angular, y con una ganancia integral `Ki` que estima de forma continua
  el *bias* del giróscopo. Referencia primaria: R. Mahony, T. Hamel,
  J.-M. Pflimlin, *"Nonlinear Complementary Filters on the Special
  Orthogonal Group,"* IEEE Transactions on Automatic Control, vol. 53,
  no. 5, pp. 1203–1218, junio 2008, DOI:
  [10.1109/TAC.2008.923738](https://doi.org/10.1109/TAC.2008.923738).
  Comparativa aplicada (plataforma robótica, no este TFG): Mei Liu,
  Yuanli Cai, Lihao Zhang, Yiqun Wang, *"Attitude Estimation Algorithm
  of Portable Mobile Robot Based on Complementary Filter,"*
  Micromachines, vol. 12, no. 11, art. 1373, 2021, DOI:
  [10.3390/mi12111373](https://doi.org/10.3390/mi12111373) (PMC8623241)
  — encuentran que Mahony usa menos cómputo que un *Extended Kalman
  Filter* con precisión de orientación similar, y lo señalan como más
  adecuado para sistemas embebidos de bajo coste. *(Corrección: este
  hallazgo estaba citado antes con el PMC ID equivocado, PMC9608764,
  que corresponde a otro trabajo (Kusaka & Tanaka) no relacionado con
  esta comparación — corregido a PMC8623241.)*
- **Madgwick — DECIDIDO, se implementa.** Plantea la orientación como un
  problema de optimización: un paso de descenso de gradiente por muestra
  que minimiza el error entre los vectores de referencia medidos y los
  predichos por el cuaternión actual, usando un jacobiano analítico
  exacto y una única ganancia ajustable `β`. El informe original
  cuantifica el coste en **109 operaciones aritméticas escalares para
  IMU (acc+gyro) o 277 para MARG (+ magnetómetro)** por actualización —
  de los pocos filtros de esta lista con una cifra de coste
  computacional real y citable. Referencia principal (revisada por
  pares): S.O.H. Madgwick, A.J.L. Harrison, R. Vaidyanathan, *"Estimation
  of IMU and MARG orientation using a gradient descent algorithm,"* 2011
  IEEE International Conference on Rehabilitation Robotics (ICORR),
  Zúrich, 2011, pp. 1–7, DOI:
  [10.1109/ICORR.2011.5975346](https://doi.org/10.1109/ICORR.2011.5975346).
  Referencia complementaria (derivación algebraica completa y la cifra
  de coste): S.O.H. Madgwick, *"An efficient orientation filter for
  inertial and inertial/magnetic sensor arrays,"* informe técnico
  interno, University of Bristol / x-io Technologies, 2010
  ([informe original de Madgwick](https://courses.cs.washington.edu/courses/cse466/14au/labs/l4/madgwick_internal_report.pdf))
  — no revisado por pares, úsese solo como apoyo del anterior.
- **Kalman (EKF/UKF)**: teóricamente óptimo bajo ruido gaussiano, pero el
  vector de estado y la linealización lo hacen el más pesado de
  implementar y ajustar. Descartado por tiempo/complejidad de ajuste, no
  por precisión (ver §7 del documento de decisiones de diseño). **Nota de
  fiabilidad de la cita:** se había anotado aquí que "un estudio que
  comparó los cuatro filtros contra una referencia robótica encontró a
  Kalman con mejor precisión, pero Madgwick y Mahony solo 0.4° peor de
  media (error medio global 3.4°)", atribuido a
  [pmc.ncbi.nlm.nih.gov/articles/PMC8069451](https://pmc.ncbi.nlm.nih.gov/articles/PMC8069451).
  Al verificar la fuente, esa cifra concreta parece ser un resultado que
  PMC8069451 **cita de otro estudio** (su referencia [15]), no un
  resultado experimental propio de PMC8069451 — no he podido confirmar
  cuál es ese estudio original. **No usar esta cifra en la memoria sin
  verificar antes su fuente primaria real** (localizar la referencia
  [15] dentro del texto completo de PMC8069451). Mientras tanto, apóyate
  en las referencias primarias de Mahony (2008) y Madgwick (2011), que sí
  están verificadas.

No encontré cifras de ciclos de reloj específicas para Xtensa/ESP32-S3 en
esta búsqueda — si esto se acaba decidiendo, habría que medirlo
directamente en el propio hardware, no fiarse de cifras de otro micro.

## Mi lectura rápida

Si tuviera que priorizar los tres, el IMU es donde el filtrado deja de ser
opcional de verdad: sin fusión de sensores, `roll`/`pitch`/`yaw` calculados
sobre gyro crudo con integración simple van a derivar de forma visible en
cuestión de segundos — eso no es "ruido fino", es un error que se acumula.
*(Actualización posterior a esta lectura inicial: el filtrado vive
finalmente en la app Flutter, no en el ESP32-S3 — ver §2 de
`especificacion_tecnica_decisiones_diseno.md` — y se implementan ambos,
Mahony y Madgwick, en vez de elegir uno solo. El coste computacional ya
no es el criterio decisivo, al correr en el móvil y no en el ESP32-S3.)*
Mahony o Madgwick son baratos de sobra en cualquier caso y ya resuelven
la mayor parte del problema sin el coste de ajuste de un Kalman. Los
termistores probablemente no necesiten nada más que un
promediado trivial, dado que el propio sensor ya hace de paso bajo. Los
FSR son el caso menos claro: no hay evidencia de que el ruido actual sea
un problema real hasta que no se mire una grabación de
`tools/plot_session.py` con ojo crítico — yo no añadiría mediana+paso bajo
a ciegas sin antes ver si el problema existe de verdad en tus datos.
