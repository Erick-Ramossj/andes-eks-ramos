#!/usr/bin/env python3
"""Genera docs/Informe_AP7_andes-eks-ramos.pdf a partir de docs/informe/informe.md.

Uso:  docs/build_informe.sh        (crea un venv local con weasyprint y markdown)
Las imágenes se leen de docs/evidencias/. Si falta alguna, el PDF muestra un
recuadro "Evidencia pendiente" y el script avisa por consola.
"""
import html
import json
import re
import sys
from pathlib import Path

import markdown
from weasyprint import HTML

DOCS = Path(__file__).resolve().parent
OUT = DOCS / "Informe_AP7_andes-eks-ramos.pdf"
datos = json.loads((DOCS / "informe" / "datos.json").read_text(encoding="utf-8"))
md = (DOCS / "informe" / "informe.md").read_text(encoding="utf-8")

faltan = []


def figura(m):
    caption, src, attrs = m.group(1), m.group(2), m.group(3) or ""
    ruta = DOCS / src
    cls = "wide" if "wide" in attrs else ("tall" if "tall" in attrs else "")
    if ruta.exists() and cls == "tall":
        cls = "full tall"
    if ruta.exists() and not cls:
        try:
            from PIL import Image
            w, h = Image.open(ruta).size
            # capturas anchas o de terminal: ancho completo para que se lea todo el contexto
            if w >= 900 or w / h > 2.2:
                cls = "full"
        except Exception:
            pass
    if ruta.exists():
        return f'<figure class="{cls}"><img src="{ruta.as_uri()}"><figcaption>{html.escape(caption.replace("`", ""))}</figcaption></figure>'
    faltan.append(src)
    return f'<figure class="pend"><div>Evidencia pendiente: {html.escape(src)}</div><figcaption>{html.escape(caption.replace("`", ""))}</figcaption></figure>'


# Las imágenes se sustituyen antes de convertir el Markdown
md = re.sub(r"!\[([^\]]*)\]\(([^)]+)\)(\{:[^}]*\})?", figura, md)
cuerpo = markdown.markdown(md, extensions=["tables", "fenced_code", "sane_lists"])


def marcar(texto):
    return re.sub(r"\[\[COMPLETAR[^\]]*\]\]", lambda m: f'<mark>{m.group(0)}</mark>', texto)


pendientes = len(re.findall(r"\[\[COMPLETAR", md)) + sum(len(re.findall(r"\[\[COMPLETAR", str(v))) for v in datos.values())
cuerpo = marcar(cuerpo)
d = {k: marcar(html.escape(v)) for k, v in datos.items()}
# html.escape rompe los corchetes dobles? no: solo & < > " '
portada = f"""
<section class="portada">
  <p class="inst">{d['institucion']}</p>
  <h1>{d['titulo']}</h1>
  <h2>{d['actividad']}</h2>
  <table class="datos">
    <tr><th>Curso</th><td>{d['curso']}</td></tr>
    <tr><th>Estudiante</th><td>{d['nombre_completo']}</td></tr>
    {('<tr><th>Código de estudiante</th><td>' + d['codigo_estudiante'] + '</td></tr>') if d['codigo_estudiante'] else ''}
    <tr><th>Docente</th><td>{d['docente']}</td></tr>
    <tr><th>Repositorio</th><td>{d['repositorio']}</td></tr>
    <tr><th>Video</th><td>{d['video']}</td></tr>
    <tr><th>Fecha</th><td>{d['fecha']}</td></tr>
  </table>
</section>
"""

css = """
@page { size: A4; margin: 14mm 14mm 14mm 14mm;
  @bottom-center { content: counter(page) " / " counter(pages); font-size: 8pt; color: #777; } }
@page :first { @bottom-center { content: none; } }
body { font-family: 'DejaVu Sans', Arial, sans-serif; font-size: 8.8pt; line-height: 1.38; color: #222; }
h1 { font-size: 22pt; margin: 0 0 6pt; color: #b3261e; }
h2 { font-size: 13pt; color: #b3261e; border-bottom: 1.5px solid #b3261e; padding-bottom: 2pt; margin: 11pt 0 5pt; break-after: avoid; }
h3 { font-size: 10.5pt; margin: 8pt 0 2pt; color: #333; break-after: avoid; }
p { margin: 3pt 0 5pt; text-align: justify; }
code { font-family: 'DejaVu Sans Mono', monospace; font-size: 8pt; background: #f2f2f2; padding: 0 2pt; border-radius: 2pt; }
table { border-collapse: collapse; width: 100%; margin: 5pt 0; font-size: 8.2pt; }
th, td { border: 1px solid #cfcfcf; padding: 3pt 5pt; text-align: left; vertical-align: top; }
th { background: #f3e9e8; }
figure { display: inline-block; vertical-align: top; width: 48.8%; margin: 4pt 0.4%; text-align: center; break-inside: avoid; }
figure img { max-width: 100%; max-height: 4.0cm; border: 1px solid #ccc; }
figure.full { display: block; width: 100%; margin: 3pt 0; }
figure.full img { max-height: 5.6cm; }
figure.tall img { max-height: 7.0cm; }
figure.wide { display: block; width: 100%; margin: 6pt 0; }
figure.wide img { max-height: 8.0cm; border: none; }
figcaption { font-size: 7.8pt; color: #555; margin-top: 2pt; font-style: italic; }
figure.pend div { border: 1.5px dashed #d9534f; color: #d9534f; padding: 16pt 0; background: #fff6f5; font-size: 8.5pt; }
mark { background: #fff3a0; padding: 0 2pt; }
.portada { page-break-after: always; padding-top: 70mm; }
.portada .inst { font-size: 12pt; color: #666; margin-bottom: 20pt; }
.portada h2 { font-size: 12pt; border: none; color: #444; margin-bottom: 26pt; }
.portada table.datos { width: 100%; font-size: 10.5pt; }
.portada th { width: 38%; }
"""

doc = f"<html><head><meta charset='utf-8'><style>{css}</style></head><body>{portada}{cuerpo}</body></html>"
HTML(string=doc, base_url=str(DOCS)).write_pdf(OUT)
print(f"PDF generado: {OUT}")
if faltan:
    print(f"AVISO: faltan {len(faltan)} evidencias en docs/evidencias/:", *faltan, sep="\n  - ")
if pendientes:
    print(f"AVISO: quedan {pendientes} marcas [[COMPLETAR]] (resaltadas en amarillo).")
