# Bibliografía para leer antes de replantear el dispositivo

Enlaces de la investigación de cero del 16 dic 2026 (ver
`estado_del_arte_competencia.md` para el análisis ya hecho). Organizados
por tema, con una línea de por qué importa cada uno. Donde no tengo
certeza total de que el título corresponda exactamente a esa URL (la
búsqueda a veces empareja título y enlace de forma aproximada), lo digo
explícitamente -- verifícalo al abrirlo antes de citarlo en la memoria.

## A. Arquitectura comparable (FSR + ESP32) -- lectura prioritaria

1. **HardwareX (2024) -- plantilla de fuerza de bajo coste, ESP32 + sensores
   piezorresistivos, CC BY 4.0, repositorio público.** El competidor
   open-source más cercano a este TFG; coste de hardware declarado ~800 USD.
   https://pmc.ncbi.nlm.nih.gov/articles/PMC11471240
2. **MDPI Sensors (2024) -- plantilla ESP32 + Wi-Fi/MQTT, limitada a 6
   canales** por las entradas ADC del ESP32 "pelado". Es el contraste
   directo que justifica haber usado 4 ADS1115 externos (16 canales).
   https://www.mdpi.com/1424-8220/24/17/5799
3. **arXiv 2509.09359 -- "Sensor Insoles: a review"** (probable; verificar
   título al abrir). Guías de diseño de plantillas sensorizadas.
   https://arxiv.org/html/2509.09359v1
4. **arXiv 2409.01174 -- sistema modular de sensores para análisis de la
   marcha y control de exoesqueletos de miembro inferior.** Metodología de
   validación de sensores comparable.
   https://arxiv.org/html/2409.01174v2
5. **DOAJ -- "Design of a low-cost force insoles to estimate ground
   reaction forces during human gait".**
   https://doaj.org/article/ca9a1542fa614d83a08d7c8acd03784b

## B. Validación / precisión de sensores de presión plantar

6. Sensors (MDPI), tabla comparativa de sensores -- PMC8272025.
   https://pmc.ncbi.nlm.nih.gov/articles/PMC8272025
7. PMC11064085 -- aparece junto a la comparativa de plantillas comerciales;
   revisar relevancia exacta al abrir.
   https://pmc.ncbi.nlm.nih.gov/articles/PMC11064085
8. PMC12371697 -- idem, revisar relevancia exacta al abrir.
   https://pmc.ncbi.nlm.nih.gov/articles/PMC12371697/
9. PMC6427154 -- aparece en el contexto de plantillas FSR de bajo coste.
   https://pmc.ncbi.nlm.nih.gov/articles/PMC6427154

## C. Aplicación médica hipotética: pie diabético / úlceras

(Recordatorio: contexto para justificar una posible línea futura, no una
capacidad actual ni certificada del prototipo.)

10. **Frontiers in Endocrinology (2023) -- calzado inteligente de descarga
    de presión**, revisión. Motiva que el dispositivo deba ser cómodo para
    uso prolongado, no solo preciso en laboratorio.
    https://www.frontiersin.org/articles/10.3389/fendo.2023.1166513/full
11. **SurroSense Rx (PMC10352841)** -- estudio con 17 pacientes con
    neuropatía diabética sobre frecuencia de alertas de descarga.
    https://pmc.ncbi.nlm.nih.gov/articles/PMC10352841
12. PMC5588829 -- contexto pie diabético, revisar relevancia al abrir.
    https://pmc.ncbi.nlm.nih.gov/articles/PMC5588829
13. PMC11085305 -- contexto pie diabético, revisar relevancia al abrir.
    https://pmc.ncbi.nlm.nih.gov/articles/PMC11085305
14. **"Smart prevention device for foot infection" (PMC3239440).**
    https://www.ncbi.nlm.nih.gov/pmc/articles/PMC3239440/
15. **Pressure-Sensing Insoles in the Neuropathic Ulcer Treatment Pathway**
    -- registro de ensayo clínico (no es un paper, pero es fuente primaria).
    https://clinicaltrials.gov/study/NCT02586519

## D. Fichas técnicas de competidores (no son papers, pero hacen falta para la comparativa)

16. Moticon OpenGo / Insole3 -- ficha técnica oficial.
    https://www.moticon.de/insole3-specs/
17. novel loadsol -- especificaciones (nota: página espejo, no el
    fabricante directo; contrastar con novel.de si se va a citar un dato
    concreto). https://novel-de.pages.dev/purchaseonline/loadsol/
18. medilogic insoles (distribuidas por Noraxon).
    https://www.noraxon.com/our-products/medilogic-insoles/

## E. Proyectos académicos de estudiantes (arquitectura comparable, sin revisión por pares)

Informes de capstone (ECE445, Illinois) con arquitecturas FSR+IMU+MCU muy
parecidas a este TFG -- útiles para comparar decisiones de diseño, no como
fuente citable de la misma categoría que A-C:

19. https://courses.grainger.illinois.edu/ece445zjui/getfile.asp?id=26125 --
    4 canales FSR + MPU6050 + ESP32-S3 + UDP sobre Wi-Fi.
20. https://courses.physics.illinois.edu/ece445/getfile.asp?id=25683 --
    8-16 sensores Interlink FSR400/402 + multiplexor CD74HC4067 + ESP32-C3 + BLE.
21. https://courses.grainger.illinois.edu/ece445zjui/getfile.asp?id=25672 --
    divisor de tensión con resistencias de 10 kΩ por FSR.
22. https://courses.grainger.illinois.edu/ece445zjui/getfile.asp?id=26013
23. https://courses.physics.illinois.edu/ece445/getfile.asp?id=25840

## Nota sobre la página explícitamente descartada

La búsqueda devolvió una página de aspecto afiliado
(`tech-462.pages.dev/.../smart-insole-pressure-zigbee-pressure-pad...`) sin
especificaciones verificables -- **no la incluyo ni la recomiendo como
lectura**, se menciona aquí solo para que conste que se descartó
deliberadamente.
