# Andes Market en Amazon EKS · S09 AP7

Infraestructura como código (Terraform) de una VPC y un clúster **Amazon EKS**, con una aplicación de 3 capas
(frontend Nginx · API Python/Flask · PostgreSQL), expuesta con un **ALB** (Ingress), escalado con **HPA**,
actualizaciones sin cortes y pipeline **GitHub Actions**.

- **Video (5–8 min):** [https://youtu.be/DtKF1BRJHms](https://youtu.be/DtKF1BRJHms)
- **Informe PDF:** [`docs/Informe_AP7_andes-eks-ramos.pdf`](docs/Informe_AP7_andes-eks-ramos.pdf)
- **Autor:** Erick Ramos · Región `us-east-1` · Etiquetas `Proyecto=AP7`, `Alumno=ramos-erick`

![Arquitectura](docs/arquitectura.svg)

## Estructura

```
andes-eks-ramos/
├── infra/            # Terraform: VPC, EKS, node group, ECR, Helm (metrics-server, ALB controller, Cluster Autoscaler)
├── apps/
│   ├── frontend/     # Nginx + HTML/JS estático (Dockerfile multi-stage, no root)
│   └── api/          # Flask + gunicorn (Dockerfile multi-stage, no root)
├── k8s/              # Kustomize: base/ + overlays/eks (ALB, gp3, ECR) + overlays/local (minikube) + extras/
├── .github/workflows/# deploy.yml (build → ECR → deploy) y ci.yml (validaciones)
├── load-test/        # k6 (prueba de 3,5 min contra /api)
├── scripts/          # bootstrap-secret, build-push, deploy, destroy, verify-destroy, local-test, curl-loop
├── docs/             # informe, diagrama, evidencias y generador del PDF
└── docker-compose.yml  # prueba local rápida sin Kubernetes
```

## Requisitos

AWS CLI v2, Terraform ≥ 1.6, kubectl, Helm 3, Docker, y k6 (o Docker/hey). Para práctica local: minikube.
Laboratorio de AWS (rol `voclabs`; IAM restringido: se usa `LabRole`), región `us-east-1`. **Costo aproximado con todo encendido: ≈ 5–9 USD por día. Destruye siempre al terminar.**

## 0 · Práctica local (gratis)

```bash
docker compose up --build          # http://localhost:8080  (tienda)  y  :8000/api/products
# o con Kubernetes local:
scripts/local-test.sh up           # minikube + overlay local
kubectl -n andes-prod port-forward svc/frontend 8080:80
scripts/local-test.sh down
```

## 1 · Crear todo en AWS (< 30 min)

```bash
aws sts get-caller-identity                       # comprobar credenciales del laboratorio
cd infra
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan
terraform apply                                   # VPC + EKS + addons + ECR (~15-20 min)
$(terraform output -raw update_kubeconfig_command)
kubectl get nodes -o wide && kubectl get pods -n kube-system && kubectl top nodes
cd ..

scripts/build-push.sh v1.0.0                      # imágenes a ECR
scripts/deploy.sh v1.0.0                          # Secret + app + HPA + Ingress; imprime la URL del ALB
```

Prueba: `curl http://<alb>/api/products` y abre `http://<alb>/` en el navegador.

## 2 · Prueba de carga y HPA

```bash
kubectl -n andes-prod get hpa -w                              # terminal 1
load-test/run.sh http://<alb>                                 # terminal 2
```

## 3 · Actualización sin cortes y rollback

```bash
scripts/curl-loop.sh http://<alb>/api/products                # terminal 1
scripts/build-push.sh v1.1.0 api                              # terminal 2
REG=$(terraform -chdir=infra output -raw ecr_registry)
kubectl -n andes-prod set image deployment/api api=$REG/andes-api:v1.1.0
kubectl -n andes-prod rollout status deployment/api
# versión rota a propósito
kubectl -n andes-prod set image deployment/api api=$REG/andes-api:v1.2.0
kubectl -n andes-prod rollout status deployment/api --timeout=60s
kubectl -n andes-prod get pods && kubectl -n andes-prod describe pod -l app=api | tail -20
kubectl -n andes-prod rollout undo deployment/api
kubectl -n andes-prod rollout history deployment/api
```

## 4 · CI/CD (GitHub Actions)

El laboratorio de AWS no permite crear proveedores OIDC ni roles de IAM, por lo que el pipeline usa las credenciales
**temporales** del laboratorio guardadas como secretos (caducan con la sesión). En una cuenta normal se cambiaría a OIDC
con `role-to-assume`.

1. En GitHub → Settings → Secrets and variables → Actions → **Secrets**, crear `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` y `AWS_SESSION_TOKEN` con los valores de la sesión del laboratorio (actualizarlos en cada sesión).
2. Un push a `main` que toque `apps/api/**` construye, sube a ECR y actualiza el Deployment.

## 5 · Destruir todo

```bash
scripts/destroy.sh       # borra Ingress (ALB) y PVC (EBS), luego terraform destroy y verifica
```

## Seguridad

Sin llaves de AWS, `.tfstate` ni contraseñas en el repositorio (`.gitignore`). El Secret de la BD se genera en el clúster
con `scripts/bootstrap-secret.sh`. Nodos en subredes privadas, imágenes no root, secretos fuera del código. IRSA/OIDC no están disponibles en el laboratorio (IAM restringido); los complementos usan el rol de los nodos.

## Informe

```bash
# copia tus capturas a docs/evidencias/ (ver docs/evidencias/README.md) y:
docs/build_informe.sh    # genera docs/Informe_AP7_andes-eks-ramos.pdf
```
