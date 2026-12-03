data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}

locals {
  cluster_name = "andes-eks-${var.apellido}"
  azs          = slice(data.aws_availability_zones.available.names, 0, var.az_count)
  account_id   = data.aws_caller_identity.current.account_id

  # Laboratorio: IAM está restringido (no se pueden crear roles ni proveedores OIDC),
  # por eso se reutilizan roles existentes.
  lab_role_arn      = "arn:aws:iam::${local.account_id}:role/${var.lab_role_name}"
  lab_user_role_arn = "arn:aws:iam::${local.account_id}:role/${var.lab_user_role_name}"
}
