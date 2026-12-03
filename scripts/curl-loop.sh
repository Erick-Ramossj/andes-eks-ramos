#!/usr/bin/env bash
# Fase 8 · Bucle de peticiones para demostrar actualización sin cortes.
# Uso: scripts/curl-loop.sh http://<alb-dns>/api/products
URL="${1:?Uso: curl-loop.sh <url>}"
while true; do
  printf '%s  ' "$(date +%H:%M:%S)"
  curl -s -o /dev/null -w 'HTTP %{http_code}  ' --max-time 3 "$URL"
  curl -s --max-time 3 -D - -o /dev/null "$URL" | grep -i '^x-api-version' | tr -d '\r' || echo "(sin respuesta)"
  sleep 0.5
done
