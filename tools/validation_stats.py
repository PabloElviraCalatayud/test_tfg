#!/usr/bin/env python3
"""Validación estadística de este dispositivo frente a una referencia
(gold standard) ya elegida -- ver documentacion/gold_standard_referencias.md
y documentacion/validacion_estadistica_metodologia.md para el porqué de
cada paso.

Pipeline, en el orden en el que tiene sentido leerlo e interpretarlo:

  1. Shapiro-Wilk sobre las DIFERENCIAS (no sobre los valores crudos) --
     comprueba si los límites de acuerdo de Bland-Altman (±1.96 SD) son
     directamente interpretables o si la distribución de diferencias no
     es normal y habría que mirarlo con más cuidado.
  2. Bland-Altman: sesgo medio (bias) + límites de acuerdo + aviso si hay
     sesgo proporcional (el error crece con la magnitud medida).
  3. Pearson (y, de forma complementaria, ICC de pingouin) como evidencia
     de apoyo -- nunca como prueba de acuerdo por sí solos.

Dependencias (no están en ningún requirements.txt del proyecto, instalar
aparte): pandas, scipy, pingouin, matplotlib.
    pip install pandas scipy pingouin matplotlib

Uso con tus propios datos (dos columnas pareadas, misma longitud, mismo
orden -- ej. la misma pisada medida por este dispositivo y por el gold
standard):

    python3 validation_stats.py --csv mi_sesion.csv \
        --device-col presion_dispositivo --reference-col presion_plataforma \
        --outdir figuras_validacion

O, si cada sistema exporta su propio CSV por separado pero ya alineado
fila a fila:

    python3 validation_stats.py --device-csv device.csv --device-col valor \
        --reference-csv gold.csv --reference-col valor \
        --outdir figuras_validacion

Modo demo (datos sintéticos, para ver el pipeline funcionando antes de
tener una sesión de validación real):

    python3 validation_stats.py --demo --outdir figuras_validacion
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from scipy import stats
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

try:
    import pingouin as pg
except ImportError:
    pg = None


# ---------------------------------------------------------------------
# Generación de datos de ejemplo
# ---------------------------------------------------------------------
def generate_demo_pair(n=60, seed=7):
    """Simula n 'pisadas' medidas por una plataforma de referencia (gold
    standard) y por este dispositivo, con un sesgo sistemático pequeño,
    un toque de sesgo proporcional (el error crece con la presión) y
    ruido -- solo para enseñar el pipeline funcionando antes de tener
    datos reales. NO son datos de tu TFG."""
    rng = np.random.default_rng(seed)
    reference = rng.uniform(200, 9000, n)  # gramos, rango típico de un FSR 0-10kg
    bias = 150.0
    proportional = 0.03
    noise = rng.normal(0, 120, n)
    device = reference + bias + proportional * reference + noise
    df = pd.DataFrame({
        "referencia_gold_standard": reference,
        "dispositivo_tfg": device,
    })
    return df


# ---------------------------------------------------------------------
# Las 3 pruebas pedidas + sus compañeras estándar (ICC)
# ---------------------------------------------------------------------
def shapiro_on_differences(diffs):
    stat, p = stats.shapiro(diffs)
    normal = p > 0.05
    verdict = (
        "no se puede descartar normalidad (p > 0.05) -- los límites de "
        "Bland-Altman (±1.96 SD) son razonablemente interpretables tal cual"
        if normal else
        "SE RECHAZA normalidad (p <= 0.05) -- interpreta los límites de "
        "Bland-Altman con cautela, o considera una transformación / un "
        "enfoque no paramétrico para los límites de acuerdo"
    )
    return {"statistic": stat, "p_value": p, "normal": normal, "verdict": verdict}


def pearson(x, y):
    r, p = stats.pearsonr(x, y)
    return {
        "r": r, "p_value": p,
        "nota": "mide asociación lineal, NO acuerdo -- ver Bland-Altman para eso",
    }


def bland_altman(x, y):
    """x = referencia (gold standard), y = este dispositivo."""
    diffs = y - x
    means = (x + y) / 2
    bias = np.mean(diffs)
    sd = np.std(diffs, ddof=1)
    loa_low, loa_high = bias - 1.96 * sd, bias + 1.96 * sd

    # Sesgo proporcional: ¿la diferencia depende de la magnitud medida?
    slope, intercept, r_prop, p_prop, _ = stats.linregress(means, diffs)
    proportional_bias = p_prop < 0.05

    return {
        "diffs": diffs, "means": means,
        "bias": bias, "sd": sd,
        "loa_low": loa_low, "loa_high": loa_high,
        "proportional_bias": proportional_bias,
        "proportional_slope": slope, "proportional_p": p_prop,
    }


def icc(x, y):
    if pg is None:
        return None
    n = len(x)
    long_df = pd.DataFrame({
        "objetivo": list(range(n)) * 2,
        "metodo": ["gold_standard"] * n + ["dispositivo"] * n,
        "valor": list(x) + list(y),
    })
    res = pg.intraclass_corr(data=long_df, targets="objetivo", raters="metodo", ratings="valor")
    # ICC(A,1): acuerdo ABSOLUTO (no solo consistencia/correlación) entre
    # los 2 métodos -- la forma correcta de reportar acuerdo instrumento-
    # vs-instrumento, equivalente a ICC(3,1) en la notación de Shrout & Fleiss.
    row = res[res["Type"] == "ICC(A,1)"].iloc[0]
    ci_col = "CI95%" if "CI95%" in res.columns else "CI95"
    return {"icc": row["ICC"], "ci95": tuple(float(v) for v in row[ci_col]), "p_value": row["pval"]}


# ---------------------------------------------------------------------
# Gráficas
# ---------------------------------------------------------------------
def plot_bland_altman(ba, title, out_path):
    fig, ax = plt.subplots(figsize=(8, 5.5))
    ax.scatter(ba["means"], ba["diffs"], alpha=0.65, color="#2E86AB", edgecolor="white", s=50)
    ax.axhline(ba["bias"], color="#C73E1D", linewidth=1.6,
               label=f"Sesgo medio = {ba['bias']:.1f}")
    ax.axhline(ba["loa_high"], color="#C73E1D", linestyle="--", linewidth=1.2,
               label=f"Límites de acuerdo (±1.96 SD) = [{ba['loa_low']:.1f}, {ba['loa_high']:.1f}]")
    ax.axhline(ba["loa_low"], color="#C73E1D", linestyle="--", linewidth=1.2)
    ax.set_xlabel("Media de los dos métodos")
    ax.set_ylabel("Diferencia (dispositivo − referencia)")
    ax.set_title(title)
    ax.legend(loc="best", fontsize=9)
    ax.grid(alpha=0.25)
    if ba["proportional_bias"]:
        ax.text(0.02, 0.02,
                 "Aviso: sesgo proporcional detectado (p={:.3f}) -- el error\n"
                 "no es constante, crece/decrece con la magnitud medida.".format(ba["proportional_p"]),
                 transform=ax.transAxes, fontsize=8.5, color="#C73E1D", va="bottom")
    fig.tight_layout()
    fig.savefig(out_path, dpi=150)
    plt.close(fig)


def plot_scatter_identity(x, y, pearson_res, title, out_path):
    fig, ax = plt.subplots(figsize=(6.5, 6.5))
    ax.scatter(x, y, alpha=0.65, color="#2E86AB", edgecolor="white", s=50)
    lims = [min(x.min(), y.min()), max(x.max(), y.max())]
    ax.plot(lims, lims, color="#888888", linestyle=":", label="Identidad (y = x)")
    ax.set_xlabel("Referencia (gold standard)")
    ax.set_ylabel("Dispositivo (este TFG)")
    ax.set_title(f"{title}\nPearson r = {pearson_res['r']:.3f} (p = {pearson_res['p_value']:.4f})")
    ax.legend(loc="best", fontsize=9)
    ax.grid(alpha=0.25)
    ax.set_aspect("equal")
    fig.tight_layout()
    fig.savefig(out_path, dpi=150)
    plt.close(fig)


# ---------------------------------------------------------------------
# Informe de texto
# ---------------------------------------------------------------------
def build_report(shapiro_res, pearson_res, ba, icc_res, label):
    lines = [f"# Informe de validación -- {label}", ""]
    lines.append("## 1. Shapiro-Wilk sobre las diferencias")
    lines.append(f"- Estadístico W = {shapiro_res['statistic']:.4f}, p = {shapiro_res['p_value']:.4f}")
    lines.append(f"- {shapiro_res['verdict']}")
    lines.append("")
    lines.append("## 2. Bland-Altman (análisis de acuerdo -- el resultado principal)")
    lines.append(f"- Sesgo medio (bias) = {ba['bias']:.2f}")
    lines.append(f"- Desviación típica de las diferencias = {ba['sd']:.2f}")
    lines.append(f"- Límites de acuerdo (95%) = [{ba['loa_low']:.2f}, {ba['loa_high']:.2f}]")
    if ba["proportional_bias"]:
        lines.append(f"- **Sesgo proporcional detectado** (pendiente={ba['proportional_slope']:.4f}, "
                      f"p={ba['proportional_p']:.4f}): el error no es constante en todo el rango.")
    else:
        lines.append(f"- Sin sesgo proporcional significativo (p={ba['proportional_p']:.4f}).")
    lines.append("")
    lines.append("## 3. Pearson y ICC (evidencia de apoyo, no sustituyen a Bland-Altman)")
    lines.append(f"- Pearson r = {pearson_res['r']:.4f} (p = {pearson_res['p_value']:.4f}) -- {pearson_res['nota']}")
    if icc_res is not None:
        ci_low, ci_high = icc_res["ci95"]
        lines.append(f"- ICC(A,1) = {icc_res['icc']:.4f} (IC95% = [{ci_low:.2f}, {ci_high:.2f}], "
                      f"p = {icc_res['p_value']:.4f})")
    else:
        lines.append("- ICC no calculado (instala `pingouin`: pip install pingouin)")
    lines.append("")
    return "\n".join(lines)


# ---------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--csv", help="Un único CSV con ambas columnas pareadas")
    ap.add_argument("--device-csv", help="CSV con la columna del dispositivo (si está en archivo aparte)")
    ap.add_argument("--reference-csv", help="CSV con la columna de referencia (si está en archivo aparte)")
    ap.add_argument("--device-col", default="dispositivo_tfg", help="Nombre de columna del dispositivo")
    ap.add_argument("--reference-col", default="referencia_gold_standard", help="Nombre de columna de referencia")
    ap.add_argument("--label", default="presión plantar", help="Qué se está validando, para los títulos")
    ap.add_argument("--demo", action="store_true", help="Generar y usar datos sintéticos de ejemplo")
    ap.add_argument("--outdir", default=".", help="Carpeta de salida para figuras e informe")
    args = ap.parse_args()

    outdir = Path(args.outdir)
    outdir.mkdir(parents=True, exist_ok=True)

    if args.demo:
        df = generate_demo_pair()
        device_col, reference_col = "dispositivo_tfg", "referencia_gold_standard"
        print("Usando datos SINTÉTICOS de demostración -- sustituye por tus propios CSVs "
              "en cuanto tengas una sesión de validación real.\n")
    elif args.csv:
        df = pd.read_csv(args.csv)
        device_col, reference_col = args.device_col, args.reference_col
    elif args.device_csv and args.reference_csv:
        d = pd.read_csv(args.device_csv)
        r = pd.read_csv(args.reference_csv)
        if len(d) != len(r):
            sys.exit(f"Error: device-csv tiene {len(d)} filas y reference-csv tiene {len(r)} -- "
                     "deben estar pareadas 1 a 1 y tener la misma longitud.")
        df = pd.DataFrame({args.device_col: d[args.device_col].values,
                            args.reference_col: r[args.reference_col].values})
        device_col, reference_col = args.device_col, args.reference_col
    else:
        sys.exit("Especifica --demo, --csv, o --device-csv junto con --reference-csv")

    x = df[reference_col].to_numpy(dtype=float)  # referencia / gold standard
    y = df[device_col].to_numpy(dtype=float)      # este dispositivo

    shapiro_res = shapiro_on_differences(y - x)
    pearson_res = pearson(x, y)
    ba = bland_altman(x, y)
    icc_res = icc(x, y)

    report = build_report(shapiro_res, pearson_res, ba, icc_res, args.label)
    print(report)

    (outdir / "informe_validacion.md").write_text(report, encoding="utf-8")
    plot_bland_altman(ba, f"Bland-Altman -- {args.label}", outdir / "bland_altman.png")
    plot_scatter_identity(x, y, pearson_res, f"Dispositivo vs. referencia -- {args.label}",
                           outdir / "dispersión_identidad.png")

    print(f"\nGuardado: {outdir / 'informe_validacion.md'}")
    print(f"Guardado: {outdir / 'bland_altman.png'}")
    print(f"Guardado: {outdir / 'dispersión_identidad.png'}")


if __name__ == "__main__":
    main()
