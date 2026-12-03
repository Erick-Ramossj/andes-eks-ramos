#!/usr/bin/env bash
# Deja la terminal lista para la demo y abre una terminal bash preparada
# (funciona igual desde fish, zsh o bash). Uso, desde la raíz del repo:
#   bash scripts/demo-env.sh
# Requiere las credenciales del laboratorio en ~/.aws/credentials.
# Para salir de la terminal preparada: exit

export DOCKER_CONTEXT=desktop-linux
export AWS_DEFAULT_REGION=us-east-1

ok()  { printf '  \033[32m✔\033[0m %s\n' "$1"; }
bad() { printf '  \033[31m✘\033[0m %s\n' "$1"; }

echo "Preparando terminal..."

if ! WHO=$(aws sts get-caller-identity --query Arn --output text 2>/dev/null); then
  bad "Credenciales caducadas o ausentes: pega las nuevas en ~/.aws/credentials y repite."
  exit 1
fi
ok "Credenciales AWS válidas"

aws eks update-kubeconfig --region us-east-1 --name andes-eks-ramos >/dev/null 2>&1 && ok "kubectl apuntando a andes-eks-ramos" || bad "No se pudo configurar kubectl"

export ALB=$(kubectl -n andes-prod get ingress andes-market -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null)
[ -n "$ALB" ] && ok "Balanceador: http://$ALB" || bad "No se encontró el ALB (¿está desplegada la app?)"

NODES=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready")
[ "$NODES" -ge 2 ] && ok "Nodos Ready: $NODES" || bad "Nodos Ready: $NODES (se esperaban 2)"

PODS=$(kubectl -n andes-prod get pods --no-headers 2>/dev/null | grep -c " Running")
ok "Pods en Running: $PODS (esperado: 5 o más)"

REPL=$(kubectl -n andes-prod get hpa api -o jsonpath='{.status.currentReplicas}' 2>/dev/null)
ok "Réplicas de la API: $REPL (para grabar deben ser 2)"

CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "http://$ALB/api/health" 2>/dev/null)
[ "$CODE" = "200" ] && ok "API responde por el ALB (HTTP 200)" || bad "API no responde por el ALB (HTTP $CODE)"
echo
echo "Terminal lista. Variable \$ALB cargada. (Para salir de esta terminal preparada: exit)"
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1
exec bash --rcfile <(echo 'PS1="(demo) \W \$ "') -i
