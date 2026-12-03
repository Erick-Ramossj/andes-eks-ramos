#!/usr/bin/env bash
# Genera el informe PDF. Requiere Python 3.10+ y las librerías del sistema de WeasyPrint (pango).
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -d .venv ]]; then
  python3 -m venv .venv
  .venv/bin/pip install -q weasyprint markdown
fi
.venv/bin/python build_informe.py
