variable "region" {
  description = "Región de AWS"
  type        = string
  default     = "us-east-1"
}

variable "apellido" {
  description = "Apellido en minúsculas; forma el nombre del clúster andes-eks-<apellido>"
  type        = string
  default     = "ramos"
}

variable "alumno" {
  description = "Valor de la etiqueta Alumno (apellido-nombre)"
  type        = string
  default     = "ramos-erick"
}

variable "kubernetes_version" {
  description = "Versión de Kubernetes con soporte estándar vigente en EKS. Verificar antes de aplicar: aws eks describe-cluster-versions"
  type        = string
  default     = "1.36"
}

variable "vpc_cidr" {
  description = "CIDR de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "az_count" {
  description = "Número de zonas de disponibilidad"
  type        = number
  default     = 2
}

variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.0.0/24", "10.0.1.0/24"]
}

variable "private_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.16.0/20", "10.0.32.0/20"]
}

variable "node_instance_types" {
  description = "Solo tipos elegibles en la capa gratuita: c7i-flex.large (recomendado) o t3.small"
  type        = list(string)
  default     = ["c7i-flex.large"]

  validation {
    condition     = alltrue([for t in var.node_instance_types : contains(["c7i-flex.large", "t3.small"], t)])
    error_message = "Solo se permiten nodos c7i-flex.large o t3.small."
  }
}

variable "node_min_size" {
  type    = number
  default = 1
}

variable "node_max_size" {
  type    = number
  default = 3
}

variable "node_desired_size" {
  type    = number
  default = 2
}

variable "budget_email" {
  description = "Correo para la alerta de AWS Budget (10 USD). Vacío = no crear el budget."
  type        = string
  default     = ""
}

variable "budget_limit_usd" {
  type    = number
  default = 10
}

variable "metrics_server_chart_version" {
  type    = string
  default = null # null = última versión del chart
}

variable "lb_controller_chart_version" {
  type    = string
  default = null
}

variable "cluster_autoscaler_chart_version" {
  type    = string
  default = null
}

variable "lab_role_name" {
  description = "Rol preexistente del laboratorio, usado por el clúster y los nodos (el laboratorio no permite crear roles de IAM)"
  type        = string
  default     = "LabRole"
}

variable "lab_user_role_name" {
  description = "Rol con el que inicia sesión el estudiante en el laboratorio; recibe permisos de administrador del clúster"
  type        = string
  default     = "voclabs"
}
