# Fase 2 · Clúster EKS con managed node group en subredes privadas.
#
# Adaptación al laboratorio de AWS: el laboratorio NO permite crear roles de IAM ni
# proveedores OIDC. Por eso el clúster y los nodos usan el rol existente LabRole, y los
# complementos (ALB controller, EBS CSI, Cluster Autoscaler) obtienen permisos del rol
# de los nodos en lugar de IRSA. En una cuenta sin esa restricción se usaría IRSA.
# Se usan recursos nativos (no el módulo comunitario) porque el módulo consulta el rol
# de la sesión con iam:GetRole, acción que el laboratorio deniega.

resource "aws_eks_cluster" "this" {
  name     = local.cluster_name
  version  = var.kubernetes_version
  role_arn = local.lab_role_arn

  vpc_config {
    subnet_ids              = module.vpc.private_subnets
    endpoint_private_access = true
    endpoint_public_access  = true # kubectl desde el equipo local
  }

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true # quien ejecuta apply es administrador
  }
}

# Complementos base. vpc-cni se instala antes que los nodos; coredns después.
resource "aws_eks_addon" "vpc_cni" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "vpc-cni"
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "kube-proxy"
}

# IMDSv2 con hop limit 2: permite que los pods lleguen a las credenciales del rol del nodo
resource "aws_launch_template" "nodes" {
  name_prefix = "${local.cluster_name}-"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name     = "${local.cluster_name}-node"
      Proyecto = "AP7"
      Alumno   = var.alumno
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Proyecto = "AP7"
      Alumno   = var.alumno
    }
  }
}

resource "aws_eks_node_group" "default" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "default"
  node_role_arn   = local.lab_role_arn
  subnet_ids      = module.vpc.private_subnets

  ami_type       = "AL2023_x86_64_STANDARD"
  instance_types = var.node_instance_types
  capacity_type  = "ON_DEMAND"

  scaling_config {
    min_size     = var.node_min_size
    max_size     = var.node_max_size
    desired_size = var.node_desired_size
  }

  launch_template {
    id      = aws_launch_template.nodes.id
    version = aws_launch_template.nodes.latest_version
  }

  update_config {
    max_unavailable = 1
  }

  # Descubrimiento del Cluster Autoscaler
  tags = {
    "k8s.io/cluster-autoscaler/enabled"               = "true"
    "k8s.io/cluster-autoscaler/${local.cluster_name}" = "owned"
  }

  depends_on = [aws_eks_addon.vpc_cni, aws_eks_addon.kube_proxy]

  lifecycle {
    ignore_changes = [scaling_config[0].desired_size] # lo administra el Cluster Autoscaler
  }
}

resource "aws_eks_addon" "coredns" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "coredns"

  depends_on = [aws_eks_node_group.default]
}

# Complementos administrados que usan el rol de los nodos (sin IRSA)
resource "aws_eks_addon" "ebs_csi" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "aws-ebs-csi-driver"

  depends_on = [aws_eks_node_group.default]
}

resource "aws_eks_addon" "cloudwatch_observability" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "amazon-cloudwatch-observability"

  depends_on = [aws_eks_node_group.default]
}
