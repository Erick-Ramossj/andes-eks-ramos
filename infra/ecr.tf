# Fase 4 · Repositorios ECR con escaneo de vulnerabilidades al subir.
resource "aws_ecr_repository" "app" {
  for_each = toset(["andes-frontend", "andes-api"])

  name                 = each.key
  image_tag_mutability = "MUTABLE"
  force_delete         = true # permite terraform destroy aunque tenga imágenes

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "app" {
  for_each   = aws_ecr_repository.app
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Conservar las ultimas 15 imagenes"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 15
      }
      action = { type = "expire" }
    }]
  })
}
