#!/usr/bin/env bash
# Ejecuta la prueba con k6 (local o vía Docker) y, si no hay ninguno, con hey.
# Uso: load-test/run.sh http://<alb-dns>
set -euo pipefail
BASE_URL="${1:?Uso: run.sh <http://alb-dns>}"
DIR="$(cd "$(dirname "$0")" && pwd)"

if command -v k6 >/dev/null; then
  k6 run -e BASE_URL="$BASE_URL" "$DIR/k6-api.js"
elif command -v docker >/dev/null; then
  docker run --rm -i --network host -e BASE_URL="$BASE_URL" grafana/k6 run - < "$DIR/k6-api.js"
elif command -v hey >/dev/null; then
  hey -z 3m -c 50 "$BASE_URL/api/burn?ms=40"
else
  echo "Instala k6, Docker o hey" >&2; exit 1
fi
