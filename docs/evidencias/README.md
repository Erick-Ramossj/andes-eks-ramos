# Evidencias del informe

Guarda aquí las capturas con **estos nombres exactos** (PNG). `docs/build_informe.sh` las incrusta en el PDF y avisa de las que falten.

| Archivo | Qué capturar |
|---|---|
| f1-plan.png | Resumen de `terraform plan` (líneas "Plan: N to add") |
| f1-vpc.png | Consola VPC: VPC, subredes y NAT Gateway |
| f2-nodes.png | `kubectl get nodes -o wide` |
| f3-kube-system.png | `kubectl get pods -n kube-system` |
| f3-top.png | `kubectl top nodes` |
| f4-ecr.png | ECR con las imágenes v1.0.0 y el escaneo |
| f5-getall.png | `kubectl get all -n andes-prod` |
| f5-productos.png | POST + GET de productos |
| f6-alb-browser.png | Navegador con la URL del ALB |
| f6-describe-ingress.png | `kubectl describe ingress andes-market -n andes-prod` |
| f7-hpa.png | `kubectl get hpa -n andes-prod -w` durante la prueba |
| f7-k6.png | Resumen final de k6 |
| f8-curl-loop.png | Bucle de curl durante la actualización a v1.1.0 |
| f8-errimagepull.png | `rollout status` + `get pods` con v1.2.0 rota |
| f8-describe.png | `kubectl describe pod` (Events) |
| f8-history.png | `rollout undo` + `rollout history` |
| f9-pipeline.png | Ejecución verde en GitHub Actions |
| f9-logs.png | Logs de la API en CloudWatch |
| f9-destroy.png | Salida de `scripts/destroy.sh` |
| f9-consola-vacia.png | Consola sin ALB / NAT / EBS |
| bonus-ca.png | Pods Pending + nodo nuevo (Cluster Autoscaler) |
| q1-rutas.png | Tabla de rutas privada con 0.0.0.0/0 → NAT |
| q2-sin-requests.png | HPA con `<unknown>` sin requests |
| q3-db-delete.png | Producto, borrado de `db-0` y producto intacto |
| costo-calculadora.png | AWS Pricing Calculator |
| q5-iam-denegado.png | Salida de `aws iam create-role` / `create-open-id-connect-provider` con AccessDenied |
