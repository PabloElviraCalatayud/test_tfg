# Estado del arte y análisis de la competencia (investigación de diciembre 2026)

Investigación hecha de cero para esta ronda de replanteamiento del proyecto
(16 dic 2026), independiente del capítulo de Estado del Arte ya existente en
`documentacion/Plantilla_TFG_251108/secciones/04_EstadoDelArte.tex`. Sirve
para decidir objetivos y alcance del dispositivo antes de abordar el sprint
final; si algo de aquí contradice al capítulo ya escrito en la memoria,
prevalece esta investigación por ser más reciente, y habrá que actualizar
el capítulo en consecuencia.

## 1. Productos comerciales de gama clínica/investigación

| Producto | Fabricante | Sensores | Conectividad | Precio aproximado | Certificación médica |
|---|---|---|---|---|---|
| **OpenGo / Insole3** | Moticon (Alemania) | 13–16 sensores de presión (capacitivos) + IMU 3D/6D | BLE | ~1495 €/par (generación anterior) + licencia de software aparte | No |
| **loadsol / loadsol Pro** | novel (Alemania) | 1–3 zonas de presión; Pro añade IMU de 6 ejes | BLE, hasta 24 h de batería | No publicado, bajo consulta | Uso clínico/investigación, no CE médico explícito |
| **medilogic** | medilogic / Noraxon | Matriz de presión de alta densidad | Cable o BLE según modelo | Gama alta, bajo cotización | Sí, en algunos mercados |
| **ORPHE INSOLE** | Orphe (Japón) | Presión + IMU, enfoque deportivo/running | — | Premio CES 2026 Innovation Award (deporte/fitness), sin ficha técnica pública completa | No (consumo deportivo) |

**Fuentes:** [moticon.de/insole3-specs](https://www.moticon.de/insole3-specs/), [moticon-launches-next-generation-opengo-sensor-insole](https://www.moticon.de/moticon-launches-next-generation-opengo-sensor-insole), [novel loadsol specs](https://novel-de.pages.dev/purchaseonline/loadsol/), [noraxon.com/medilogic-insoles](https://www.noraxon.com/our-products/medilogic-insoles/), [ces.tech/ces-innovation-awards/2026/orphe-insole](https://www.ces.tech/ces-innovation-awards/2026/orphe-insole/).

Ninguno de los tres fabricantes clínicos (Moticon, novel, medilogic) incluye
**sensado de temperatura** en el propio calzado; todos miden solo presión
(y en los modelos "Pro"/superiores, orientación vía IMU). Todos son
sistemas cerrados: la app y la nube son propietarias del fabricante, no hay
acceso al dato RAW ni a los esquemáticos.

## 2. Alternativas académicas/open-source de bajo coste

- **HardwareX (2024)**: plantilla de fuerza con sensores piezorresistivos y
  ESP32, licencia CC BY 4.0, repositorio público en Mendeley Data. Coste de
  hardware declarado: **~800 USD** — un orden de magnitud por debajo de
  Moticon, pero todavía lejos de "bajo coste" en términos absolutos.
  ([pmc.ncbi.nlm.nih.gov/articles/PMC11471240](https://pmc.ncbi.nlm.nih.gov/articles/PMC11471240))
- **MDPI Sensors (2024)**: plantilla con sensores piezorresistivos, ESP32 y
  transmisión por Wi-Fi/MQTT. Los autores señalan como limitación que el
  ESP32 (no S3) solo tiene 6 entradas analógicas utilizables, por lo que se
  quedaron en **6 canales de presión** — justo el tipo de limitación de
  hardware que este TFG evita usando ADS1115 externos.
  ([mdpi.com/1424-8220/24/17/5799](https://mdpi.com/1424-8220/24/17/5799))
- **Proyectos de capstone universitario (2025-2026)**: arquitecturas muy
  similares a la de este TFG (FSR + IMU + ESP32 + BLE/Wi-Fi), con 4 a 16
  canales de presión, multiplexores analógicos o varios ADC. Ninguno de los
  encontrados declara sensado de temperatura ni publica un repositorio
  completo y mantenido.
  ([courses.grainger.illinois.edu](https://courses.grainger.illinois.edu/ece445zjui/getfile.asp?id=26125), [courses.physics.illinois.edu](https://courses.physics.illinois.edu/ece445/getfile.asp?id=25683))

## 3. Aplicación médica hipotética: prevención de úlceras del pie diabético

(Recordatorio obligatorio: este dispositivo **no es un producto médico ni
está certificado**; lo que sigue es contexto de investigación que justifica
una posible aplicación futura, no una afirmación de uso clínico actual.)

- Una revisión de 2023 en *Frontiers in Endocrinology* describe calzado
  inteligente con sensores y retroalimentación para detectar puntos de
  presión elevada y redistribuir carga; concluye que llevar el calzado de
  descarga la mayor parte del día se asocia a menor riesgo de
  re-ulceración — lo que motiva que un dispositivo deba ser **cómodo y
  discreto para uso prolongado**, no solo preciso en el laboratorio.
  ([frontiersin.org/articles/10.3389/fendo.2023.1166513](https://www.frontiersin.org/articles/10.3389/fendo.2023.1166513/full))
- El sistema comercial **SurroSense Rx** (estudio con 17 pacientes con
  neuropatía diabética) encontró que hace falta un mínimo de alertas (una
  cada 2 h) para que el paciente responda de forma óptima a los avisos de
  descarga — relevante si en el futuro se añadiera retroalimentación en la
  app, aunque esta TFG no lo implementa todavía.
  ([pmc.ncbi.nlm.nih.gov/articles/PMC10352841](https://pmc.ncbi.nlm.nih.gov/articles/PMC10352841))
- La asimetría de temperatura cutánea plantar es, por sí misma, un
  precursor clínico ya validado en la literatura de pie diabético — lo que
  da peso real al hecho de que este TFG mida temperatura y ningún
  competidor comercial encontrado lo haga.

## 4. Conclusión para el replanteamiento del dispositivo

1. **Ningún competidor, ni comercial ni académico, combina presión +
   temperatura + IMU de 9 grados de libertad en una sola plantilla.** Es el
   diferenciador más defendible del proyecto y debería ser el titular de la
   propuesta de valor (ver `propuesta_de_valor.md`).
2. El listón de coste de hardware a batir no es "gratis": es **~800 USD**
   (HardwareX) por el lado académico y **miles de euros** por el lado
   comercial. Con 4 ADS1115 + ESP32-S3 + 16 sensores pasivos (FSR+NTC), este
   proyecto puede argumentar de forma creíble un coste bastante menor,
   pero hace falta el número real de la tabla de costes (pendiente en el
   capítulo de Metodología) para poder afirmarlo con una cifra, no solo
   cualitativamente.
3. La limitación de canales ADC del ESP32 "pelado" (6-10 canales útiles)
   que otros proyectos académicos arrastran ya está resuelta en este
   proyecto mediante 4 ADS1115 externos (16 canales) — merece mencionarse
   explícitamente como ventaja técnica, no solo como detalle de
   implementación.
4. Ser **código abierto de extremo a extremo** (firmware + app + hardware)
   solo lo comparte el HardwareX 2024; ni Moticon, ni novel, ni medilogic,
   ni ORPHE publican nada. Si al final se decide publicar el repositorio,
   es otro diferenciador real frente a los tres fabricantes comerciales.
