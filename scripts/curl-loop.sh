#!/usr/bin/env bash
# Fase 8 · Bucle de peticiones para demostrar actualización sin cortes.
# Uso: scripts/curl-loop.sh http://<alb-dns>/api/products
URL="${1:?Uso: curl-loop.sh <url>}"
H=$(mktemp)
trap 'rm -f "$H"' EXIT
while true; do
  CODE=$(curl -s -o /dev/null -D "$H" -w '%{http_code}' --max-time 3 "$URL")
  VER=$(grep -i '^x-api-version' "$H" 2>/dev/null | tr -d '\r' | cut -d' ' -f2)
  printf '%s  HTTP %s  X-Api-Version: %s\n' "$(date +%H:%M:%S)" "$CODE" "${VER:--}"
  sleep 0.5
done
