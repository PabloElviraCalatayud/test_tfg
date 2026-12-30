# Metodología estadística para validar el dispositivo contra un patrón de referencia

Documento de lectura (no de implementación) sobre cómo se valida
estadísticamente que un dispositivo de medida nuevo da resultados
utilizables frente a un instrumento de referencia ya establecido. Cubre
los tres métodos que ya conocías (Shapiro-Wilk, Pearson, Bland-Altman) y
dos complementos estándar que probablemente también necesites (ICC y el
coeficiente de concordancia de Lin). El objetivo es que decidas tú qué
aplicar, no que esto decida por ti.

## 1. Por qué una correlación alta NO significa que dos métodos coincidan

Antes de entrar en cada técnica, el punto más importante de todo este
documento: **el coeficiente de correlación de Pearson mide si dos
variables varían juntas (asociación lineal), no si coinciden en valor
(acuerdo)**. Es el error metodológico más común en este tipo de estudio,
y es literalmente la razón por la que existe el método Bland-Altman.

Bland y Altman lo explican con un ejemplo real en su artículo original: a
pesar de tener una correlación de 0.94 entre dos instrumentos, estos
mostraban una falta de acuerdo clínicamente relevante entre sí. Una
correlación alta puede convivir perfectamente con un sesgo sistemático
constante (el dispositivo nuevo siempre mide, por ejemplo, un 10% por
encima del de referencia) porque Pearson es insensible a ese tipo de
desviación respecto a la línea de identidad (y=x); además, el valor de r
depende del rango de valores de la muestra, no es una propiedad fija del
par de instrumentos.
([Bland & Altman, 1986, Lancet](https://jhanley.biostat.mcgill.ca/bios601/Surveys/BlandAltman1986.pdf);
revisión posterior de "mitos y racionalidad" sobre el uso de Bland-Altman:
[PMC5324427](https://pmc.ncbi.nlm.nih.gov/articles/PMC5324427))

A pesar de que este artículo tiene más de 18 000 citas, la literatura
sigue mostrando estudios que reportan solo correlación, regresión o ANOVA
donde deberían reportar límites de acuerdo — así que esto que estás
leyendo ahora es precisamente el punto donde más fácil es equivocarse.
([seguimiento de citas y persistencia del error, PMC8572982](https://pmc.ncbi.nlm.nih.gov/articles/PMC8572982))

## 2. Shapiro-Wilk: el paso previo, sobre las diferencias, no sobre los valores brutos

El test de Shapiro-Wilk (Shapiro & Wilk, 1965, *Biometrika*) comprueba si
una muestra proviene de una distribución normal.
([artículo original](https://webm.ue.katowice.pl/tstachurski/Shapiro%20i%20Wilk%20(1965).pdf);
la tabla original solo cubría muestras de hasta 50 casos, luego ampliada
por [Royston 1992](https://link.springer.com/article/10.1007/BF01891203))

Aquí no se aplica a tus lecturas de presión/temperatura en sí, sino **a
las diferencias entre tu dispositivo y el de referencia, muestra a
muestra**. La razón: el método Bland-Altman (sección siguiente) calcula
sus límites de acuerdo como media ± 1.96 desviaciones típicas, una fórmula
que solo es válida si esas diferencias siguen (aproximadamente) una
distribución normal. Shapiro-Wilk es el filtro que te dice si puedes
confiar en esos límites tal cual, o si necesitas transformar los datos
(p. ej. logarítmica, si el error crece con la magnitud) o recurrir a un
intervalo no paramétrico.

## 3. Bland-Altman: el análisis de acuerdo en sí

El artículo seminal es Bland JM, Altman DG, "Statistical methods for
assessing agreement between two methods of clinical measurement", *The
Lancet*, 1986;1(8476):307-310.
([PubMed](https://pubmed.ncbi.nlm.nih.gov/2868172/) ·
[texto completo](https://www-users.york.ac.uk/~mb55/meas/ba.htm))

El procedimiento, para cada par de medidas (tu dispositivo, la
referencia):
1. Calcular la **diferencia** (dispositivo − referencia) y la **media**
   de ambas, para cada observación.
2. Dibujar un gráfico de dispersión: eje X = media de las dos medidas,
   eje Y = diferencia. Esto es el "gráfico de Bland-Altman".
3. Calcular el **sesgo** (bias): la media de todas las diferencias — te
   dice si tu dispositivo tiende a medir sistemáticamente por encima o
   por debajo de la referencia.
4. Calcular los **límites de acuerdo**: sesgo ± 1.96 × desviación típica
   de las diferencias. Si las diferencias son normales (paso 2), el 95%
   de las observaciones futuras deberían caer dentro de ese intervalo.
5. **Decidir si esos límites son aceptables** — y esto es importante:
   Bland-Altman no te da un "aprobado/suspenso" automático. Eres tú (o el
   contexto clínico/de uso) quien decide si ±2g de presión o ±0.3°C de
   temperatura es una diferencia que importa o no para el uso previsto.

Dos comprobaciones adicionales sobre el propio gráfico, antes de
confiar en los límites:
- **Sesgo proporcional**: si los puntos del gráfico muestran una
  tendencia (la diferencia crece o decrece con la magnitud de la medida,
  en vez de dispersarse igual en todo el rango), un único intervalo fijo
  de ±1.96 SD no representa bien el error a lo largo de todo el rango de
  medida — hace falta un modelo de regresión de las diferencias o
  límites de acuerdo variables.
- **Heterocedasticidad**: si la dispersión de los puntos (no la
  tendencia, sino cuánto "abanican" verticalmente) crece con la
  magnitud, de nuevo el intervalo fijo es optimista en un extremo del
  rango y pesimista en el otro.

## 4. ICC y el coeficiente de concordancia de Lin: lo que falta en tu lista

Mencionas Shapiro-Wilk, Pearson y Bland-Altman, pero un estudio de
validación de un sensor/wearable frente a una referencia suele incluir
también estos dos, porque cada uno aporta algo que los anteriores no dan:

- **Coeficiente de correlación intraclase (ICC)**: a diferencia de
  Pearson, el ICC sí puede configurarse para medir *acuerdo absoluto* (no
  solo asociación), y es el más habitual en estudios de fiabilidad/
  reproducibilidad de instrumentos de medida clínicos.
- **Coeficiente de concordancia de Lin (CCC)**: Lin LI, "A concordance
  correlation coefficient to evaluate reproducibility", *Biometrics*,
  1989;45(1):255-268
  ([PubMed](https://pubmed.ncbi.nlm.nih.gov/2720055/) ·
  [corrección de 2000](https://pubmed.ncbi.nlm.nih.gov/10783799/) si se
  cita la varianza del estadístico). El CCC combina en un único número la
  correlación de Pearson *y* una penalización por cualquier desviación
  respecto a la línea de identidad (sesgo + diferencia de escala), con la
  fórmula ρc = 2·ρ·σx·σy / (σx² + σy² + (μx − μy)²) — por eso se describe
  a veces como "lo que Pearson debería haber sido" para estudios de
  acuerdo.

En estudios reales de validación de wearables es habitual ver ICC, CCC y
Bland-Altman reportados **juntos**, no como alternativas excluyentes — por
ejemplo, validaciones de frecuencia cardiaca de pulseras deportivas
calculan los tres a la vez frente al dispositivo de referencia (un pectoral
ECG), junto con el error porcentual absoluto medio.
([ejemplo con Fitbit Charge 4](https://humanfactors.jmir.org/2023/1/e48270/PDF))
No existe un consenso único sobre qué métricas son obligatorias para
sensores vestibles — una revisión reciente señala explícitamente que no
hay un estándar metodológico único en este campo, así que la elección
final es, otra vez, tuya según lo que quieras poder afirmar.

## 5. El orden en el que se aplican en un estudio real

1. **Shapiro-Wilk** sobre las diferencias (dispositivo − referencia).
   ¿Son aproximadamente normales?
2. Si sí → **Bland-Altman** con los límites de acuerdo clásicos
   (sesgo ± 1.96 SD) como análisis principal de acuerdo. Si no → o bien
   se transforma la variable (log, raíz) y se repite el paso 1, o se
   reportan límites no paramétricos (percentiles de las diferencias en
   vez de media ± 1.96 SD).
3. Inspección visual del gráfico de Bland-Altman: ¿hay sesgo
   proporcional? ¿hay heterocedasticidad? Si los hay, los límites fijos
   del paso 2 no cuentan toda la historia y conviene decirlo
   explícitamente en vez de ocultarlo.
4. **Pearson (o Spearman si no hay normalidad)** y **ICC/CCC** se
   reportan como evidencia *complementaria*, nunca como el resultado
   principal del estudio de acuerdo — exactamente al revés de lo que
   hace la mayoría de estudiantes la primera vez que se enfrenta a esto
   (y de lo que, según la literatura citada en la sección 1, siguen
   haciendo muchos estudios publicados).

## 6. Cómo encaja esto en este proyecto

Para aplicar cualquiera de esto hace falta un **dataset emparejado**: la
misma sesión de uso medida simultáneamente por este dispositivo y por el
patrón de referencia que elijas (ver
`documentacion/gold_standard_referencias.md`, que cubre justo esa
decisión). Sin ese emparejamiento no hay diferencia que calcular ni
gráfico de Bland-Altman que dibujar — es el requisito previo real, no un
detalle técnico.

Una vez exista ese dataset, hay un script de Python (pandas + scipy,
construido aparte de este documento) que implementa exactamente el
pipeline de la sección 5 — Shapiro-Wilk, Bland-Altman con detección de
sesgo proporcional, Pearson/Spearman e ICC/CCC — probado con datos
sintéticos y listo para recibir tus datos reales en cuanto los tengas.
