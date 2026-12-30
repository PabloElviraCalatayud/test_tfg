# Propuesta de valor y posicionamiento

Derivado de `estado_del_arte_competencia.md`. Pensado para releer en 5
minutos antes de retocar objetivos del dispositivo o escribir la
introducción/conclusiones de la memoria.

## Qué es

Una plantilla sensorizada (ESP32-S3 + 12 FSR + 4 termistores NTC + IMU de 9
grados de libertad, transmisión BLE a una app Flutter propia) que mide
presión plantar, temperatura cutánea y orientación/movimiento del pie
simultáneamente, en un único dispositivo de bajo coste y de hardware y
software completamente abiertos. **Prototipo de demostración, no un
dispositivo médico ni regulado.**

## Las tres ventajas defendibles frente a lo que existe hoy

1. **Presión + temperatura + IMU en un solo dispositivo.** Ningún
   competidor encontrado (Moticon, novel/loadsol, medilogic, ORPHE, ni las
   alternativas académicas de bajo coste) mide temperatura. La asimetría de
   temperatura plantar es un precursor clínico ya validado para el pie
   diabético, así que este no es un sensor "de relleno": abre una vía de
   aplicación hipotética que los demás productos no pueden ni plantear.
2. **16 canales analógicos reales sin los límites del ESP32 desnudo.**
   Los proyectos académicos comparables se quedan en 6-10 canales por las
   entradas ADC del propio microcontrolador; aquí los 4 ADS1115 externos
   (2 buses I2C, validados en hardware) eliminan ese techo, permitiendo
   además separar limpiamente qué chip alimenta FSR y cuál termistores.
3. **Todo abierto, de principio a fin.** Firmware (ESP-IDF), app (Flutter)
   y, si se decide publicar, el propio diseño de PCB en KiCad. Ni los
   fabricantes clínicos ni el proyecto HardwareX más cercano cubren las
   tres capas a la vez con documentación reproducible.

## Lo que NO se puede defender (todavía) y hay que decir con cuidado

- **No hay cifra de coste real.** La tabla de materiales existe en la
  memoria pero sin precios (pendiente). Sin eso, "más barato que Moticon"
  es una afirmación cualitativa, no cuantitativa -- hace falta el número
  antes de usarlo como argumento fuerte en conclusiones.
- **No hay validación clínica ni de campo con usuarios reales con
  neuropatía/pie diabético.** La aplicación médica es, y debe seguir
  siendo, presentada como hipótesis de trabajo futuro, nunca como
  capacidad actual del prototipo.
- **No está certificado ni es comparable en precisión** a un sistema
  clínico de referencia (Pedar, F-Scan) sin una validación cuantitativa
  propia -- de ahí la importancia de los huecos de Resultados pendientes de
  medir (precisión del contador de pasos frente a conteo manual, etc.).

## Una frase para usar en la introducción/conclusiones de la memoria

> A diferencia de los sistemas comerciales de referencia (Moticon OpenGo,
> novel loadsol), centrados únicamente en presión plantar e IMU, y de las
> alternativas académicas de bajo coste, limitadas por el número de
> entradas analógicas del propio microcontrolador, este prototipo añade
> sensado de temperatura cutánea -- un precursor clínico conocido en el
> pie diabético -- sin sacrificar canales de presión, gracias al uso de
> conversores analógico-digitales externos, y publica el diseño completo
> de hardware y software.
