# Control de costos: alerta a 10 USD (se crea solo si defines budget_email).
resource "aws_budgets_budget" "ap7" {
  count = var.budget_email == "" ? 0 : 1

  name         = "${local.cluster_name}-budget"
  budget_type  = "COST"
  limit_amount = tostring(var.budget_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }
}
