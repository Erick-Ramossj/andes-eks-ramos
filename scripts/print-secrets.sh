#!/usr/bin/env bash
# Muestra los 3 valores que hay que copiar como secretos en GitHub (desde ~/.aws/credentials).
F="$HOME/.aws/credentials"
get() { awk -F= -v k="$1" '$1==k {sub(/^[^=]*=/,""); print; exit}' "$F"; }
echo
echo "Crea (o actualiza) estos 3 secretos en:"
echo "  https://github.com/Erick-Ramossj/andes-eks-ramos/settings/secrets/actions"
echo
for k in aws_access_key_id aws_secret_access_key aws_session_token; do
  n=$(echo "$k" | tr a-z A-Z)
  echo "── Nombre: $n"
  echo "   Valor : $(get $k)"
  echo
done
