mock_provider "aws" {}

variables {
  aws_account_id     = "123456789012"
  availability_zones = ["us-east-1a", "us-east-1b"]
}

run "homolog_topology" {
  command = plan

  assert {
    condition = toset(keys(output.ecr_repository_urls)) == toset([
      "solidarytech-ngo-service",
      "solidarytech-donation-service",
      "solidarytech-volunteer-service",
    ])
    error_message = "Os nomes dos repositórios ECR devem corresponder aos workflows dos serviços."
  }

  assert {
    condition     = toset(keys(output.postgres_databases)) == toset(["ngo", "donation"]) && toset(keys(output.database_secret_arns)) == toset(["ngo", "donation"])
    error_message = "ONG e doação devem ter bancos e segredos próprios."
  }

  assert {
    condition     = length(output.private_subnet_ids) == 2 && length(output.database_subnet_ids) == 2
    error_message = "O ambiente exige sub-redes de aplicação e banco em duas zonas."
  }
}

run "reject_open_eks_endpoint" {
  command = plan

  variables {
    eks_public_access_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.eks_public_access_cidrs]
}
