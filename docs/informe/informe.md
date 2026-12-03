## 1. Resumen y arquitectura

Andes Market es una tienda en línea cuyo catálogo corre en una sola máquina virtual y se cae en las campañas de alto tráfico. Este trabajo migra la aplicación a Amazon EKS: una red y un clúster creados completamente con Terraform, una aplicación de tres capas (frontend, API y base de datos), exposición pública con un ALB, escalado automático, actualizaciones sin cortes y un pipeline de GitHub Actions. Al final, todo el ambiente se destruye.

![Arquitectura objetivo: VPC, EKS y servicios AWS](arquitectura.svg){: .wide}

**Decisiones principales**

| Tema | Decisión |
|---|---|
| IaC | Terraform ≥ 1.6 con los módulos `terraform-aws-modules/vpc` y `eks`; complementos instalados con `helm_release`, de modo que `terraform apply` deja el clúster listo sin pasos manuales. |
| Nodos | Managed node group de 2 × `c7i-flex.large` (mín. 1, máx. 3) en subredes privadas. |
| API | Python 3.12 + Flask + gunicorn. Endpoints `GET/POST /api/products`, más `/api/health`, `/api/ready` y `/api/burn` (carga acotada para la prueba del HPA). |
| Base de datos | PostgreSQL 16 como StatefulSet de 1 réplica con PVC de 5 Gi (EBS gp3) y Service headless. |
| Identidad | El laboratorio de AWS deniega la creación de roles de IAM y de proveedores OIDC (`iam:CreateRole`, `iam:CreateOpenIDConnectProvider`), por lo que no se pudo usar IRSA ni OIDC. El clúster y los nodos usan el rol existente `LabRole`, y los complementos toman sus permisos del rol de los nodos. Los pods acceden a esas credenciales por IMDSv2 con `hop limit 2`. Se explica en la sección de preguntas (pregunta 5). |
| Bonificación | Cluster Autoscaler (+1): agrega un nodo cuando hay pods en estado Pending. |

Todos los recursos llevan las etiquetas `Proyecto=AP7` y `Alumno=ramos-erick` (`default_tags` del proveedor AWS y etiquetas en la plantilla de lanzamiento de los nodos).

## 2. Evidencias por fase

### Fase 1 · Red base con IaC

La VPC `10.0.0.0/16` se define en `infra/vpc.tf`: 2 zonas de disponibilidad, 2 subredes públicas (`10.0.0.0/24`, `10.0.1.0/24`) y 2 privadas (`10.0.16.0/20`, `10.0.32.0/20`), Internet Gateway y un único NAT Gateway. Las subredes públicas llevan `kubernetes.io/role/elb=1` y las privadas `kubernetes.io/role/internal-elb=1`.

![Resumen de `terraform plan`](evidencias/f1-plan.png)

![VPC, subredes y NAT Gateway en la consola de AWS](evidencias/f1-vpc.png)

### Fase 2 · Clúster EKS

El clúster `andes-eks-ramos` se crea en `infra/eks.tf` con recursos nativos de Terraform (`aws_eks_cluster`, `aws_eks_node_group`) y un managed node group en las subredes privadas. El laboratorio no permite crear el proveedor OIDC, así que IRSA no está habilitado; el clúster y los nodos usan el rol `LabRole`. El acceso local se configura con `aws eks update-kubeconfig`.

![`kubectl get nodes -o wide`: nodos en estado Ready](evidencias/f2-nodes.png)

### Fase 3 · Complementos del clúster

metrics-server y el AWS Load Balancer Controller se instalan con Helm desde Terraform (`infra/addons.tf`). Como el laboratorio no permite IRSA, el controlador, el EBS CSI driver (complemento administrado) y el Cluster Autoscaler obtienen sus permisos del rol de los nodos (`LabRole`). El StorageClass `gp3` está en `k8s/overlays/eks/storageclass-gp3.yaml`.

![`kubectl get pods -n kube-system`](evidencias/f3-kube-system.png)

![`kubectl top nodes`](evidencias/f3-top.png)

### Fase 4 · Imágenes en ECR

Los dos Dockerfile son multi-stage y ejecutan como usuario no root (API: UID 10001; frontend: `nginx-unprivileged`). Los repositorios `andes-api` y `andes-frontend` se crean con escaneo al subir y se publican con la etiqueta `v1.0.0` (`scripts/build-push.sh`).

![Repositorios ECR con las imágenes `v1.0.0` y el resultado del escaneo](evidencias/f4-ecr.png)

### Fase 5 · Despliegue de la aplicación

Todo vive en el namespace `andes-prod` y se aplica con Kustomize (`k8s/`). La base de datos usa un StatefulSet con `volumeClaimTemplates` de 5 Gi y credenciales en un Secret que genera `scripts/bootstrap-secret.sh` con una contraseña aleatoria, por lo que no hay secretos en el repositorio. La API toma `DB_HOST`, `DB_PORT` y `DB_NAME` de un ConfigMap y las credenciales del Secret. Cada contenedor declara `requests`, `limits`, `readinessProbe` y `livenessProbe`.

![`kubectl get all -n andes-prod`](evidencias/f5-getall.png)

![Creación y listado de un producto que llega a la base de datos](evidencias/f5-productos.png)

### Fase 6 · Exposición con Ingress (ALB)

El Ingress (`ingressClassName: alb`, `scheme: internet-facing`) enruta `/` al frontend y `/api` a la API. El ALB se crea en las subredes públicas y envía el tráfico directamente a las IP de los pods (`target-type: ip`).

![La tienda abierta desde la URL pública del ALB](evidencias/f6-alb-browser.png)

![`kubectl describe ingress andes-market -n andes-prod`](evidencias/f6-describe-ingress.png)

### Fase 7 · Escalado automático

El HPA de la API (`k8s/base/hpa.yaml`) mantiene entre 2 y 6 réplicas con un objetivo del 60 % de CPU. La prueba de carga (`load-test/k6-api.js`) dura más de 3 minutos y golpea `/api/burn` y `/api/products`.

![`kubectl get hpa -w`: subida de réplicas durante la prueba y descenso posterior](evidencias/f7-hpa.png)

![Resumen de k6 al terminar la prueba](evidencias/f7-k6.png)

### Fase 8 · Actualización sin cortes y rollback

La estrategia es `RollingUpdate` con `maxUnavailable: 0` y `maxSurge: 1`. Se publicó `v1.1.0` con un cambio visible y se actualizó mientras corría un bucle de `curl` (`scripts/curl-loop.sh`). Luego se desplegó a propósito una `v1.2.0` con una etiqueta de imagen inexistente, se diagnosticó y se revirtió.

![Bucle de `curl` durante la actualización a v1.1.0: todas las respuestas HTTP 200](evidencias/f8-curl-loop.png)

![Pod en `ErrImagePull`/`ImagePullBackOff` con `kubectl rollout status` y `kubectl get pods`](evidencias/f8-errimagepull.png)

![Diagnóstico con `kubectl describe pod` (sección Events)](evidencias/f8-describe.png)

![`kubectl rollout undo` y `kubectl rollout history`](evidencias/f8-history.png)

El diagnóstico: [[COMPLETAR: explicar con tus palabras qué mostró Events, por qué la actualización no cortó el servicio y qué hizo el rollback]].

### Fase 9 · CI/CD, observabilidad y limpieza

El workflow `.github/workflows/deploy.yml` se ejecuta en cada push a `main`: construye la imagen de la API, la sube a ECR y actualiza el Deployment con `kubectl set image`. Como el laboratorio no permite crear un proveedor OIDC ni roles, el pipeline usa las credenciales temporales de la sesión del laboratorio, guardadas como secretos cifrados del repositorio de GitHub (nunca en el código); caducan con la sesión y se renuevan en cada una. Los logs llegan a CloudWatch con el complemento `amazon-cloudwatch-observability`.

![Ejecución exitosa del pipeline en GitHub Actions](evidencias/f9-pipeline.png)

![Logs de la API en CloudWatch](evidencias/f9-logs.png)

![Salida de `scripts/destroy.sh` (terraform destroy y verificación)](evidencias/f9-destroy.png)

![Consola de AWS sin ALB, NAT Gateway ni volúmenes EBS](evidencias/f9-consola-vacia.png)

### Bonificación · Cluster Autoscaler

Se instaló el Cluster Autoscaler (con los permisos del rol de los nodos) y descubrimiento automático por etiquetas del node group. Para provocarlo se aplicó `k8s/extras/overprovision.yaml`, cuyos pods piden más CPU de la disponible y quedan en Pending hasta que se agrega un tercer nodo.

![Pods Pending y nodo nuevo agregado por el Cluster Autoscaler](evidencias/bonus-ca.png)

## 3. Preguntas de comprensión

**1. ¿Por qué los nodos están en subredes privadas y qué función cumple el NAT Gateway? ¿Qué dejaría de funcionar si lo eliminas con el clúster activo?**

Los nodos no tienen IP pública ni ruta de entrada desde Internet. Esto reduce la superficie de ataque: el único punto de entrada es el ALB, que reenvía solo los puertos de la aplicación. El NAT Gateway, ubicado en una subred pública, permite la salida de los nodos hacia Internet, sin aceptar conexiones entrantes. Lo necesitan para descargar imágenes (ECR, `registry.k8s.io`, Docker Hub) y para llamar a las APIs públicas de AWS (STS, ECR, CloudWatch, EKS).

Si se elimina con el clúster activo, los pods que ya corren y el tráfico del ALB siguen funcionando, porque ese tráfico es interno a la VPC. Pero dejarían de funcionar los pods nuevos o reprogramados, que no podrían descargar imágenes (`ImagePullBackOff`), y el nodo que se reemplace o escale, que no podría unirse correctamente. También fallarían los componentes que usan IRSA, porque no pueden obtener credenciales de STS: el controlador del ALB no reconciliaría cambios y el EBS CSI driver no podría crear ni adjuntar volúmenes. Además, los logs dejarían de llegar a CloudWatch. No eliminé el NAT del clúster para no romper el ambiente; la tabla de rutas privada muestra que `0.0.0.0/0` sale por él.

![Tabla de rutas de la subred privada: `0.0.0.0/0` hacia el NAT Gateway](evidencias/q1-rutas.png)

**2. Quita los requests de CPU del Deployment de api. ¿El HPA sigue escalando? Explica por qué y demuéstralo.**

No. Con un objetivo de tipo `Utilization`, el HPA calcula `uso actual de CPU / request de CPU` de cada pod. Sin `requests` no existe el denominador, y el HPA reporta `<unknown>` en la columna de destinos y emite el evento `FailedGetResourceMetric: missing request for cpu`; las réplicas se quedan en el mínimo aunque haya carga. Hay un detalle: si se quita solo el `requests` pero se deja el `limits`, Kubernetes copia el límite como request, así que para la demostración hay que quitar ambos. Para escalar sin requests habría que usar un objetivo de tipo `AverageValue`, que compara el uso absoluto de CPU, o escalar por una métrica personalizada.

![HPA con `<unknown>` y el evento `FailedGetResourceMetric` al quitar requests y limits](evidencias/q2-sin-requests.png)

**3. Borra el pod de la base de datos. ¿Se pierden los productos? ¿Qué objetos de Kubernetes lo evitan y cómo?**

No se pierden. El pod se borró, pero el dato no vive en el pod sino en un volumen EBS. El StatefulSet crea el PVC `data-db-0` desde `volumeClaimTemplates`, y ese PVC está enlazado a un PersistentVolume respaldado por un disco EBS gp3 (aprovisionado por el StorageClass `gp3` y el EBS CSI driver). El StatefulSet recrea el pod con la misma identidad (`db-0`), de modo que vuelve a montar el mismo PVC; el Service headless mantiene el nombre DNS `db-0.db`. Los datos solo se perderían si se borra el PVC (con `reclaimPolicy: Delete`, también se borra el disco). Un volumen EBS pertenece a una sola zona de disponibilidad, por lo que el pod nuevo se programa en un nodo de esa misma zona.

![Producto creado, pod `db-0` eliminado y el producto presente tras la recreación](evidencias/q3-db-delete.png)

**4. ¿Qué diferencia hay entre readinessProbe y livenessProbe? ¿Qué pasaría en tu aplicación si configuras mal cada una?**

La *readiness* responde "¿puedo recibir tráfico ahora?": si falla, el pod se quita de los endpoints del Service y del target group del ALB, pero no se reinicia. La *liveness* responde "¿el proceso sigue sano?": si falla repetidamente, el kubelet reinicia el contenedor.

En mi aplicación, `/api/ready` consulta la base de datos y `/api/health` no. Si la readiness apunta a una ruta inexistente, ningún pod llegaría a Ready; el Service no tendría endpoints y el ALB devolvería 502/503. Durante un despliegue, con `maxUnavailable: 0`, el rollout quedaría detenido y se conservarían los pods antiguos, que siguen sirviendo. Si la liveness estuviera mal, por ejemplo apuntando a una ruta que devuelve 404 o con un `timeoutSeconds` demasiado corto, el kubelet reiniciaría los pods en bucle (`CrashLoopBackOff`). Por eso la liveness de la API no consulta la base de datos: una caída momentánea de PostgreSQL reiniciaría todas las réplicas a la vez sin arreglar nada.

**5. ¿Por qué usar IRSA (o Pod Identity) y OIDC en lugar de llaves de acceso de AWS, tanto en el clúster como en el pipeline?**

Las llaves de acceso son credenciales de larga duración: si se filtran (en un repositorio, un log o una imagen), sirven hasta que alguien las revoque, y tienen que rotarse a mano. Con IRSA, cada ServiceAccount recibe un token firmado por el proveedor OIDC del clúster; el pod lo intercambia con STS (`AssumeRoleWithWebIdentity`) por credenciales temporales que caducan y se renuevan solas. Cada ServiceAccount se asocia a un rol distinto con mínimo privilegio, mientras que con el rol del nodo todos los pods comparten los mismos permisos. Además, cada llamada queda atribuida a su rol en CloudTrail. En el pipeline ocurre lo mismo con OIDC: GitHub emite un token por ejecución y el rol de AWS confía solo en `repo:<usuario>/<repositorio>:ref:refs/heads/main`, de modo que no hay ningún secreto de AWS guardado en GitHub y un fork o una rama distinta no pueden asumir el rol.

**Cómo lo resolví en este laboratorio.** Comprobé que el laboratorio deniega `iam:CreateRole` y `iam:CreateOpenIDConnectProvider`, por lo que no se pueden crear los roles por ServiceAccount ni los proveedores OIDC del clúster y de GitHub. Como alternativa usé el rol existente `LabRole`: los pods del controlador del ALB, del EBS CSI y del Cluster Autoscaler toman permisos del rol de los nodos (credenciales temporales vía IMDSv2), y el pipeline usa las credenciales temporales de la sesión como secretos del repositorio. No hay llaves de larga duración en el código ni en el repositorio, pero se pierde el mínimo privilegio por pod y el pipeline depende de renovar los secretos en cada sesión. Es una limitación del entorno, no una decisión de diseño.

![Evidencia de que el laboratorio deniega la creación de roles y de proveedores OIDC](evidencias/q5-iam-denegado.png)

**6. ¿Cuánto costaría tu ambiente encendido 24/7 durante un mes y qué dos cambios harías para reducir ese costo?**

Estimación con precios de lista de us-east-1 (730 horas por mes):

| Componente | Cálculo | USD/mes |
|---|---|---|
| Plano de control EKS | 0,10 USD/h | 73,00 |
| 2 nodos c7i-flex.large | 2 × ≈0,085 USD/h | ≈124 |
| NAT Gateway (+ tráfico) | 0,045 USD/h + datos | ≈33 |
| ALB | 0,0225 USD/h + LCU | ≈22 |
| IPv4 públicas (NAT + ALB) | 3 × 0,005 USD/h | ≈11 |
| EBS (discos de nodos y PVC) | ≈45 GB gp3 | ≈4 |
| CloudWatch (logs, Container Insights) y ECR | estimado | ≈9 |
| **Total** | | **≈ 276** |

![Estimación en AWS Pricing Calculator](evidencias/costo-calculadora.png)

Dos cambios para reducirlo: **(1) apagado programado**: destruir o escalar el clúster a cero fuera del horario de uso, por ejemplo 12 horas diarias de lunes a viernes, lo que elimina cerca del 70 % del costo por hora de nodos, NAT y ALB (el plano de control se destruye junto con el clúster). **(2) Nodos Spot y un solo nodo en ambientes no productivos**: los nodos Spot cuestan hasta un 70 % menos y, con una sola réplica de nodo en desarrollo, el gasto de cómputo se reduce a la mitad. Una tercera opción es sustituir el NAT Gateway por una instancia NAT pequeña en entornos de práctica.

## 4. Problemas encontrados y cómo los resolví

| Problema | Causa | Solución |
|---|---|---|
| [[COMPLETAR: problema 1]] | [[COMPLETAR]] | [[COMPLETAR]] |
| [[COMPLETAR: problema 2]] | [[COMPLETAR]] | [[COMPLETAR]] |
| [[COMPLETAR: problema 3]] | [[COMPLETAR]] | [[COMPLETAR]] |

## 5. Costo y limpieza final

El ambiente se destruyó al terminar cada jornada con `scripts/destroy.sh`, que primero elimina el Ingress (ALB) y los PVC (volúmenes EBS) y después ejecuta `terraform destroy`. `scripts/verify-destroy.sh` confirma que no quedan clústeres, balanceadores, NAT Gateways, volúmenes ni direcciones IP elásticas.
