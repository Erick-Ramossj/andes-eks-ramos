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

El HPA de la API (`k8s/base/hpa.yaml`) mantiene entre 2 y 6 réplicas con un objetivo del 60 % de CPU sobre un request de 250m. La prueba de carga (`load-test/k6-api.js`, 3 min 40 s y hasta 60 usuarios virtuales) golpea `/api/burn` y `/api/products`. Resultado: la CPU subió a 171–189 % y el HPA pasó de 2 a 4 y a 6 réplicas en unos 30 segundos; k6 completó 26 170 peticiones con una sola fallida (0,004 %) y un p95 de 455 ms. Al terminar la carga, las réplicas bajaron de 6 a 5, 3 y finalmente 2 en unos 7 minutos.

![`kubectl get hpa -w`: subida de réplicas durante la prueba y descenso posterior](evidencias/f7-hpa.png)

![Resumen de k6 al terminar la prueba](evidencias/f7-k6.png)

### Fase 8 · Actualización sin cortes y rollback

La estrategia es `RollingUpdate` con `maxUnavailable: 0` y `maxSurge: 1`. Se publicó `v1.1.0` (la API la reporta en la cabecera `X-Api-Version` y en el campo `version` de la respuesta) y se actualizó mientras corría un bucle de `curl` (`scripts/curl-loop.sh`). Luego se desplegó a propósito una `v1.2.0` con una etiqueta de imagen inexistente, se diagnosticó y se revirtió.

**Un corte detectado y corregido.** En una primera ejecución el bucle registró una única respuesta HTTP 502 durante el cambio de versión. La causa: con `target-type: ip`, el ALB tarda unos segundos en retirar de su grupo de destino un pod que ya está terminando, y en ese intervalo le sigue enviando tráfico. Se corrigió con un `preStop` de 20 segundos y `terminationGracePeriodSeconds: 45` en la API y el frontend, de modo que el pod sigue atendiendo mientras el ALB lo retira. En la ejecución que se muestra a continuación las 45 peticiones respondieron HTTP 200.

![Actualización de la API a v1.1.0 con `kubectl set image`](evidencias/f8-update.png)

![Bucle de `curl` durante la actualización a v1.1.0: todas las respuestas HTTP 200](evidencias/f8-curl-loop.png)

![Pod en `ErrImagePull`/`ImagePullBackOff` con `kubectl rollout status` y `kubectl get pods`](evidencias/f8-errimagepull.png)

![Diagnóstico con `kubectl describe pod` (sección Events)](evidencias/f8-describe.png)

![`kubectl rollout undo` y `kubectl rollout history`](evidencias/f8-history.png){: .tall}

**Diagnóstico.** En `Events` el pod nuevo muestra `Failed to pull image "…/andes-api:v1.2.0": … NotFound … failed to resolve reference` y después `ErrImagePull` e `ImagePullBackOff`: el contenedor nunca arrancó porque esa etiqueta no existe en ECR. El `describe` descarta otras causas: el pod sí fue programado en un nodo (`Scheduled`) y los contenedores de inicialización sí corrieron; solo falla la descarga de la imagen de la API. La actualización no cortó el servicio porque con `maxUnavailable: 0` Kubernetes no retira ningún pod antiguo hasta que el nuevo esté `Ready`; como el nuevo nunca llegó a estarlo, los dos pods de `v1.1.0` siguieron sirviendo (`rollout status` terminó por tiempo, no por error de servicio). `rollout undo` volvió a la revisión anterior y `rollout history` muestra las revisiones; el Deployment quedó otra vez con 2 pods `Running`.

### Fase 9 · CI/CD, observabilidad y limpieza

El workflow `.github/workflows/deploy.yml` se ejecuta en cada push a `main`: construye la imagen de la API, la sube a ECR y actualiza el Deployment con `kubectl set image`. Como el laboratorio no permite crear un proveedor OIDC ni roles, el pipeline usa las credenciales temporales de la sesión del laboratorio, guardadas como secretos cifrados del repositorio de GitHub (nunca en el código); caducan con la sesión y se renuevan en cada una. Los logs llegan a CloudWatch con el complemento `amazon-cloudwatch-observability`.

![Ejecución exitosa del pipeline en GitHub Actions](evidencias/f9-pipeline.png)

![Logs de la API en CloudWatch](evidencias/f9-logs.png)

El ambiente se destruyó al terminar cada jornada con `scripts/destroy.sh`, que primero elimina el Ingress (ALB) y los PVC (volúmenes EBS) y después ejecuta `terraform destroy`. `scripts/verify-destroy.sh` confirma que no quedan clústeres, balanceadores, NAT Gateways, instancias, volúmenes, direcciones IP elásticas, VPC ni repositorios ECR con la etiqueta `Proyecto=AP7`. La cuenta del laboratorio contiene además recursos de otros proyectos que no pertenecen a esta práctica (por ejemplo instancias `farmagro-*`); por eso la verificación filtra por la etiqueta del proyecto y no se tocaron.

![Salida de `scripts/destroy.sh` (terraform destroy y verificación)](evidencias/f9-destroy.png)

![Verificación posterior: sin clústeres, balanceadores, NAT Gateways, volúmenes ni IP elásticas](evidencias/f9-verify.png)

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

![Se eliminan los requests y limits del Deployment api con `kubectl patch`](evidencias/q2-patch.png)

![`kubectl describe hpa api`: `missing request for cpu` y `FailedGetResourceMetric`; el HPA deja de escalar](evidencias/q2-sin-requests.png)

**3. Borra el pod de la base de datos. ¿Se pierden los productos? ¿Qué objetos de Kubernetes lo evitan y cómo?**

No se pierden. El pod se borró, pero el dato no vive en el pod sino en un volumen EBS. El StatefulSet crea el PVC `data-db-0` desde `volumeClaimTemplates`, y ese PVC está enlazado a un PersistentVolume respaldado por un disco EBS gp3 (aprovisionado por el StorageClass `gp3` y el EBS CSI driver). El StatefulSet recrea el pod con la misma identidad (`db-0`), de modo que vuelve a montar el mismo PVC; el Service headless mantiene el nombre DNS `db-0.db`. Los datos solo se perderían si se borra el PVC (con `reclaimPolicy: Delete`, también se borra el disco). Un volumen EBS pertenece a una sola zona de disponibilidad, por lo que el pod nuevo se programa en un nodo de esa misma zona.

![Productos antes de borrar el pod, borrado de `db-0` y recreación del pod por el StatefulSet](evidencias/q3-db-delete.png)

![Los mismos productos tras la recreación de `db-0`: los datos se conservaron](evidencias/q3-db-despues.png)

**4. ¿Qué diferencia hay entre readinessProbe y livenessProbe? ¿Qué pasaría en tu aplicación si configuras mal cada una?**

La *readiness* responde "¿puedo recibir tráfico ahora?": si falla, el pod se quita de los endpoints del Service y del target group del ALB, pero no se reinicia. La *liveness* responde "¿el proceso sigue sano?": si falla repetidamente, el kubelet reinicia el contenedor.

En mi aplicación, `/api/ready` consulta la base de datos y `/api/health` no. Si la readiness apunta a una ruta inexistente, ningún pod llegaría a Ready; el Service no tendría endpoints y el ALB devolvería 502/503. Durante un despliegue, con `maxUnavailable: 0`, el rollout quedaría detenido y se conservarían los pods antiguos, que siguen sirviendo. Si la liveness estuviera mal, por ejemplo apuntando a una ruta que devuelve 404 o con un `timeoutSeconds` demasiado corto, el kubelet reiniciaría los pods en bucle (`CrashLoopBackOff`). Por eso la liveness de la API no consulta la base de datos: una caída momentánea de PostgreSQL reiniciaría todas las réplicas a la vez sin arreglar nada.

**5. ¿Por qué usar IRSA (o Pod Identity) y OIDC en lugar de llaves de acceso de AWS, tanto en el clúster como en el pipeline?**

Las llaves de acceso son credenciales de larga duración: si se filtran (en un repositorio, un log o una imagen), sirven hasta que alguien las revoque, y tienen que rotarse a mano. Con IRSA, cada ServiceAccount recibe un token firmado por el proveedor OIDC del clúster; el pod lo intercambia con STS (`AssumeRoleWithWebIdentity`) por credenciales temporales que caducan y se renuevan solas. Cada ServiceAccount se asocia a un rol distinto con mínimo privilegio, mientras que con el rol del nodo todos los pods comparten los mismos permisos. Además, cada llamada queda atribuida a su rol en CloudTrail. En el pipeline ocurre lo mismo con OIDC: GitHub emite un token por ejecución y el rol de AWS confía solo en `repo:<usuario>/<repositorio>:ref:refs/heads/main`, de modo que no hay ningún secreto de AWS guardado en GitHub y un fork o una rama distinta no pueden asumir el rol.

**Cómo lo resolví en este laboratorio.** Comprobé que el laboratorio deniega `iam:CreateRole` y `iam:CreateOpenIDConnectProvider`, por lo que no se pueden crear los roles por ServiceAccount ni los proveedores OIDC del clúster y de GitHub. Como alternativa usé el rol existente `LabRole`: los pods del controlador del ALB, del EBS CSI y del Cluster Autoscaler toman permisos del rol de los nodos (credenciales temporales vía IMDSv2), y el pipeline usa las credenciales temporales de la sesión como secretos del repositorio. No hay llaves de larga duración en el código ni en el repositorio, pero se pierde el mínimo privilegio por pod y el pipeline depende de renovar los secretos en cada sesión. Es una limitación del entorno, no una decisión de diseño.

![Evidencia de que el laboratorio deniega la creación de roles y de proveedores OIDC](evidencias/q5-iam-denegado.png)

**6. ¿Cuánto costaría tu ambiente encendido 24/7 durante un mes y qué dos cambios harías para reducir ese costo?**

Estimación calculada a mano con precios de lista de us-east-1 (730 horas por mes); son valores aproximados:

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

Dos cambios para reducirlo: **(1) apagado programado**: destruir o escalar el clúster a cero fuera del horario de uso, por ejemplo 12 horas diarias de lunes a viernes, lo que elimina cerca del 70 % del costo por hora de nodos, NAT y ALB (el plano de control se destruye junto con el clúster). **(2) Nodos Spot y un solo nodo en ambientes no productivos**: los nodos Spot cuestan hasta un 70 % menos y, con una sola réplica de nodo en desarrollo, el gasto de cómputo se reduce a la mitad. Una tercera opción es sustituir el NAT Gateway por una instancia NAT pequeña en entornos de práctica.

## 4. Problemas encontrados y cómo los resolví

| Problema | Causa | Solución |
|---|---|---|
| El laboratorio no permite IRSA ni OIDC | `iam:CreateRole` y `iam:CreateOpenIDConnectProvider` devuelven `AccessDenied` (pregunta 5) | Clúster y nodos con el rol existente `LabRole`; los complementos usan el rol de los nodos y el pipeline usa credenciales temporales como secretos de GitHub. |
| `terraform plan` fallaba con el módulo de EKS | El módulo consulta el rol de la sesión con `iam:GetRole`, acción denegada por una política explícita | Reemplazar el módulo por recursos nativos (`aws_eks_cluster`, `aws_eks_node_group`). |
| Kubernetes 1.34 estaba en soporte extendido | Consultado con `aws eks describe-cluster-versions`; el soporte extendido cuesta más | Usar la versión 1.36, con soporte estándar hasta agosto de 2027. |
| Pods de la API en `CrashLoopBackOff` | gunicorn necesita un directorio temporal y el sistema de archivos era de solo lectura (`No usable temporary directory`) | Montar un volumen `emptyDir` en `/tmp`, manteniendo `readOnlyRootFilesystem`. |
| ECR no escaneaba las imágenes | Docker las publicaba como índice OCI con atestaciones, que el escaneo básico no analiza | Construir con `--provenance=false --sbom=false` (script y pipeline). |
| Un HTTP 502 durante la actualización | El ALB (`target-type: ip`) tarda en retirar el pod que termina | `preStop` de 20 s y `terminationGracePeriodSeconds: 45`; segunda prueba: 45 de 45 respuestas HTTP 200. |
