variable "name" { type = string }
variable "services" { type = set(string) }

resource "aws_secretsmanager_secret" "database" {
  for_each                = var.services
  name                    = "${var.name}/${each.key}-service/database"
  description             = "Credenciais PostgreSQL da aplicacao ${each.key}-service"
  recovery_window_in_days = 7
}

output "database_secret_arns" {
  value = { for service, secret in aws_secretsmanager_secret.database : service => secret.arn }
}
