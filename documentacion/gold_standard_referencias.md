# Referencias "gold standard" para validar este dispositivo

Investigación de apoyo para decidir **contra qué comparar** los datos de
este TFG (12 FSR, 4 NTC, IMU de 9 GDL), no una decisión ya tomada. Léase
junto a `estado_del_arte_competencia.md`: ese documento cubre Moticon,
novel loadsol y medilogic como **competidores comerciales** (el
posicionamiento de mercado del producto); este documento pregunta algo
distinto -- **qué instrumento usar como referencia de verdad terreno** en
un estudio de validación. No son el mismo papel: loadsol, por ejemplo,
aparece en la literatura tanto siendo validado él mismo contra una
plataforma, como haciendo de referencia para sistemas más baratos -- el
papel depende del estudio, no es inherente al aparato.

## 1. Presión plantar

No hay un único "gold standard" universalmente aceptado: la propia
literatura compara sistemas entre sí y encuentra discrepancias incluso
entre los que se usan habitualmente como referencia.

- **Plataformas de laboratorio (novel emed, Zebris FDM/WDM)**: estáticas o
  de paso único, no se llevan puestas -- son, en general, la referencia
  más citada para validar sistemas *in-shoe* (dentro del calzado), no al
  revés. Giacomozzi (2010, *Gait & Posture*) comparó varias tecnologías de
  sensor y encontró el menor error en novel emed.
  ([pubmed.ncbi.nlm.nih.gov/20399101](https://pubmed.ncbi.nlm.nih.gov/20399101))
- **novel pedar (in-shoe)**: en un estudio de calibración con vejiga de
  presión conocida, pedar obtuvo el RMSE más bajo (2.6-3.5 kPa, según la
  fuente) frente a medilogic y Tekscan, que mostraron peor validez.
  ([jfootankleres.biomedcentral.com](https://jfootankleres.biomedcentral.com/articles/10.1186/1757-1146-7-S1-A67))
- **Tekscan F-Scan / Matscan (in-shoe / plataforma portátil)**: resultados
  mixtos entre estudios -- Giacomozzi (2010) encontró RMSE<2.5% con
  calibración ad hoc compleja; McPoil, Cornwall & Yamada (1995) comparando
  directamente EMED vs. F-Scan concluyeron que EMED salía mejor en validez
  y fiabilidad, cuestionando la medida de fuerza normal del F-Scan.
  ([experts.nau.edu](https://experts.nau.edu/en/publications/a-comparison-of-two-in-shoe-plantar-pressupe-measurement-systems/))
  Zammit, Menz & Munteanu (2010) encontraron fiabilidad test-retest
  moderada-buena para Matscan en 30 adultos sanos.
  ([pmc.ncbi.nlm.nih.gov/articles/PMC2902454](https://pmc.ncbi.nlm.nih.gov/articles/PMC2902454))
- **Aviso importante**: un estudio de 2025 (*The Foot*, doi
  10.1016/j.foot.2025.102190) comparando 3 plataformas y 2 sistemas
  in-shoe encontró ICC entre pobre (<0.5) y, en el mejor caso, moderado
  (0.5-0.75) para presión pico -- **ni siquiera los sistemas "de
  referencia" concuerdan bien entre sí**. Elegir uno no garantiza que tus
  cifras sean comparables a las de otro estudio que use un sistema
  distinto; hay que decirlo explícitamente al reportar resultados.

## 2. Eventos de marcha / parámetros espacio-temporales (para validar el detector de pasos y la fase de marcha derivada de la IMU)

- **Plataformas de fuerza (AMTI, Kistler)**: el verdadero gold standard de
  laboratorio para el instante exacto de contacto/despegue del pie, pero
  limitadas por cuántas placas hay y si el pie pisa exactamente encima.
- **Captura de movimiento óptica (Vicon, Qualisys)**: referencia habitual
  para detectar eventos por trayectoria de marcadores (p.ej. Vicon Nexus
  "Autocorrelate Events" junto a placas de fuerza, en estudios de
  validación de OptoGait).
  ([eprints.staffs.ac.uk](https://eprints.staffs.ac.uk/4828/1/Journals_Template_optogait_V_vicon_Final%20%284%29.pdf))
- **Alfombras instrumentadas (GAITRite, Zeno Walkway)**: más accesibles que
  cámaras+marcadores, limitadas a marcha recta sobre la alfombra. Se usan
  habitualmente como "gold standard" práctico para velocidad/cadencia/
  tiempo de paso frente a sensores portátiles: un estudio de 2025 (MDPI
  Sensors) usó Zeno como referencia para validar IMUs APDM y una cámara
  Azure Kinect, comparando con MAE, correlación de Pearson y
  Bland-Altman -- exactamente el mismo paquete de métodos por el que
  preguntaste. Su propia validación frente a vídeo 3D reporta ICC ~0.99
  para velocidad y cadencia.
  ([mdpi.com/1424-8220/25/17/5501](https://mdpi.com/1424-8220/25/17/5501))

No encontré una comparación directa que incluyera OptiTrack específicamente
-- si tu universidad tiene OptiTrack en vez de Vicon, su papel en un
estudio de validación es equivalente (ambos son captura óptica con
marcadores).

## 3. Temperatura cutánea plantar

- **Termografía infrarroja clínica (FLIR u homólogo)**: es la referencia
  real en la literatura de pie diabético. Silva et al. usaron una FLIR E60
  con emisividad fijada a 0.98 para evaluar fiabilidad intra/inter-
  examinador de la termografía plantar en personas con diabetes.
  ([pmc.ncbi.nlm.nih.gov/articles/PMC5883893](https://pmc.ncbi.nlm.nih.gov/articles/PMC5883893))
  Otro estudio con cámara Fluke encontró ICC ≥0.90 test-retest en 6 puntos
  plantares.
  ([pmc.ncbi.nlm.nih.gov/articles/PMC6220103](https://pmc.ncbi.nlm.nih.gov/articles/PMC6220103))
- **Validación directa de un dispositivo frente a cámara FLIR de
  referencia**: Burokienė et al., "Foot Temperature Measurement in People
  With Diabetes: Validation of a Non-Contact Thermal Device", compara un
  sistema propio (InvCam) contra una cámara FLIR de referencia (RefCam) --
  es la lectura más directamente aplicable a este TFG (comparar un sensor
  propio de bajo coste contra termografía clínica).
  ([epublications.vu.lt](https://epublications.vu.lt/object/elaba:265513712/265513712.pdf))
- **Umbral clínico de referencia**: una diferencia de ≥2.2°C entre puntos
  simétricos de ambos pies es el marcador de alarma más citado en la
  literatura -- pero un análisis post-hoc de un ensayo en el Reino Unido
  encontró que ese umbral no siempre predice una úlcera posterior
  ([pmc.ncbi.nlm.nih.gov/articles/PMC11571440](https://pmc.ncbi.nlm.nih.gov/articles/PMC11571440)),
  coherente con el tono que ya mantiene este proyecto: es un indicador de
  investigación, no un diagnóstico.

## 4. Accesibilidad real para un TFG (esto importa tanto como el ranking técnico)

- **Inalcanzable con este presupuesto/plazo**: placas de fuerza de
  laboratorio, Vicon/Qualisys, novel emed/pedar completos -- equipos de
  varios miles a decenas de miles de euros, normalmente solo dentro de un
  laboratorio de biomecánica o un departamento de fisioterapia/ciencias
  del deporte, con reserva de uso con semanas de antelación.
- **Plausible si tu universidad tiene la infraestructura**: si existe una
  facultad de ciencias del deporte, fisioterapia o podología con alguno de
  los sistemas anteriores, una única sesión prestada/concertada (aunque
  sea de 1-2 horas) ya daría un dataset pareado válido para Bland-Altman
  sin tener que comprar nada. Merece la pena preguntarlo directamente al
  tutor (Alberto Cruz) o al departamento antes de descartarlo.
- **Realista sin ayuda externa**:
  1. **Calibración estática de los FSR contra pesos conocidos** (una
     báscula de cocina calibrada o pesas de gimnasio + una célula de carga
     barata si se consigue una) -- no valida la dinámica de la marcha,
     pero sí valida honestamente la curva de conversión presión-tensión
     de cada canal, que ahora mismo no está verificada contra nada.
  2. **Conteo manual con cronómetro**, ya usado en el `ROADMAP.md` para el
     contador de pasos -- sigue siendo una referencia legítima y barata
     para precisión de detección de pasos, aunque no mida presión ni
     temperatura.
  3. **Termómetro de infrarrojos de mano (no clínico, pero calibrado)**
     como referencia de temperatura de bajo coste si no hay acceso a una
     FLIR clínica -- más barato (decenas de euros) y ya usado como
     comparador en al menos un estudio citado arriba.
