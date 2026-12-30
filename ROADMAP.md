# Roadmap final — hasta el 31 de diciembre de 2026

Generado el 16 dic 2026. Fecha límite fijada por el usuario: **31 dic 2026
(15 días)**. Este documento es la fuente de verdad del plan: sobrevive a
reinicios de contenedor porque vive en git. Cada tarea tiene también una
*issue* en GitHub (agrupadas en *milestones* por fase) para notificaciones;
si ambos alguna vez no coinciden, **este archivo manda**.

## ⚠️ Lectura obligatoria antes de nada

La memoria **se entrega en LaTeX/PDF, no impresa** -- elimina todo el riesgo
de plazos de imprenta que este documento contemplaba antes. Con eso fuera,
el mayor riesgo real del plan pasa a ser el **envío de la PCB** (fase 3),
no el trabajo técnico en sí (software y memoria están ya muy avanzados --
ver auditoría más abajo).

**Pregunta al tutor (Alberto Cruz) si una PCB fabricada es requisito
estricto de la entrega**, o si basta con el hardware ya validado en
breadboard/dev-kit + el diseño de PCB documentado como plano final. Si la
respuesta es "no hace falta fabricarla", el plan entero deja de depender
de un envío internacional y el riesgo baja muchísimo. (Tarea movida a la
Fase 1 -- ya no bloquea el arranque.)

## Punto de partida real (auditoría del 16 dic 2026)

No se parte de cero ni de lejos:

- **Firmware**: completo. ADS1115 ×4 (2 buses I2C, direcciones GND/VCC,
  "validado en hardware" según el propio código), IMU LSM9DS1, BLE, OTA.
- **App Flutter**: completa (dashboard, historial, sesiones + export CSV,
  debug, OTA).
- **Memoria LaTeX**: sin huecos en Resumen, Introducción, Estado del Arte,
  Desarrollo, ODS y Conclusiones. Quedan exactamente **9 huecos
  `\pendiente{}`**: 7 en Resultados (medidas físicas) y 2 en Metodología
  (horas y costes reales).
- **PCB**: diseño existente pero **con un error que hay que corregir**
  antes de fabricar -- usa un esquema de 1 bus I2C con 4 direcciones
  (incluida la variante "ADDR atado a SDA/SCL" que el propio firmware
  descarta por frágil). Hay que rehacerlo con el esquema de 2 buses ya
  validado (GPIO8/9 y GPIO4/5, direcciones simples GND/VCC).
- **Carcasa 3D (plantilla + tobillera)**: la memoria la da por hecha pero
  no hay ni un archivo 3D en el repositorio. Estado real por confirmar.
- **Backend MQTT→PostgreSQL→Grafana**: la memoria lo da por hecho pero no
  hay rastro en el repositorio. Estado real por confirmar.

## Plan de contingencia (léelo ahora, no cuando ya sea tarde)

**Si la PCB no ha llegado hacia el 24-25 de diciembre**, no esperar más:
presentar con el hardware de breadboard/dev-kit ya validado y documentar
el diseño de PCB final (esquemático + layout) como "trabajo futuro:
fabricación". Es una estrategia académica legítima y habitual, no un
fracaso -- mejor que arriesgar la entrega por un envío fuera de tu control.

---

## Fase 0 — Leer antes de replantear (16-17 dic, hoy/mañana)

- [ ] Leer la bibliografía curada en
      `documentacion/bibliografia_para_leer.md` (papers de arquitectura
      comparable, validación de sensores, aplicación médica hipotética y
      fichas técnicas de competidores) antes de tocar objetivos del
      dispositivo

## Fase 1 — Arranque operativo + validación física (17-19 dic)

No depende de que llegue la PCB nueva: lo operativo se resuelve hablando/
mirando, y las medidas se hacen sobre el prototipo de breadboard/dev-kit
que el firmware ya da por validado.

- [ ] Preguntar al tutor si la PCB fabricada es requisito estricto
- [ ] Confirmar estado real de la carcasa 3D (¿existe ya? ¿dónde?)
- [ ] Confirmar estado real del backend MQTT→PostgreSQL→Grafana
- [ ] Corregir el esquemático/PCB de pull-ups al esquema de 2 buses I2C
      validado (GPIO8/9, GPIO4/5, direcciones GND/VCC)
- [ ] Encargar la fabricación de la PCB corregida con envío exprés
      **(el ítem más urgente de todo el plan — cuanto antes se pida, mejor)**
- [ ] Medir consumo en reposo con BLE conectado (antes y después de
      optimización)
- [ ] Medir autonomía estimada de batería
- [ ] Medir alcance efectivo de la conexión BLE
- [ ] Sesión de caminata real con conteo manual en paralelo, para la
      precisión del contador de pasos
- [ ] Medir tiempo medio de reconexión BLE tras pérdida de señal
- [ ] Rellenar los 7 huecos `\pendiente{medir}` de `06_Resultados.tex`
      con las cifras obtenidas

## Fase 2 — Carcasa 3D (17-22 dic, en paralelo con la Fase 1)

- [ ] Localizar o diseñar el modelo 3D de la plantilla + tobillera
- [ ] Imprimir
- [ ] Probar el ensamblaje físico completo (sensores + PCB/breadboard +
      carcasa) cuanto antes, para detectar problemas mecánicos con tiempo
      de reaccionar

## Fase 3 — Fabricación de la PCB (20-26 dic, bloqueante y fuera de tu control)

- [ ] Seguimiento del envío
- [ ] **Punto de decisión: 24-25 dic.** Si no hay confirmación de llegada
      inminente, activar el plan de contingencia y dejar de esperar
- [ ] Al llegar: montar/soldar, verificar continuidad y hacer una lectura
      de los 16 canales por consola antes de integrar en la carcasa

## Fase 4 — Integración final y memoria (27-29 dic)

- [ ] Montaje final dentro de la carcasa (PCB definitiva o breadboard si
      se activó la contingencia)
- [ ] Prueba funcional de extremo a extremo con el montaje definitivo
- [ ] Rellenar los 2 huecos de Metodología (horas reales, costes con
      precios reales de los componentes comprados)
- [ ] Última lectura completa de la memoria
- [ ] Recompilar `main.pdf` y subirlo a git

## Fase 5 — Entrega (30-31 dic)

- [ ] Entrega final (compilar y subir el PDF/fuente LaTeX -- no se imprime)
- [ ] Día 31 libre como margen de seguridad -- úsalo solo si algo de lo
      anterior se retrasa, no lo planifiques de antemano

---

## Seguimiento

- Este archivo: fuente de verdad, con checkboxes.
- GitHub: un *milestone* por fase (con fecha límite) y una *issue* por
  tarea, para recibir notificaciones. Si quieres que marque una tarea como
  hecha en ambos sitios a la vez, dímelo y lo actualizo.
