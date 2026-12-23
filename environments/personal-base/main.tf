variable "aws_region" {
  type    = string
  default = "us-east-2"
}

variable "aws_account_id" {
  type        = string
  description = "Conta AWS pessoal autorizada para a demonstração."

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "Informe o ID AWS de 12 algarismos."
  }
}

module "ecr" {
  source = "../../modules/ecr"
  repositories = [
    "solidarytech-ngo-service",
    "solidarytech-donation-service",
    "solidarytech-volunteer-service",
  ]
}

module "workload_secrets" {
  source   = "../../modules/workload-secrets"
  name     = "solidarytech-personal-demo"
  services = ["ngo", "donation"]
}

output "ecr_repository_urls" { value = module.ecr.repository_urls }
output "database_secret_arns" { value = module.workload_secrets.database_secret_arns }
