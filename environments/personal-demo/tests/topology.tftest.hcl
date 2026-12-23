mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  aws_account_id     = "123456789012"
  availability_zones = ["us-east-2a", "us-east-2b"]
}

run "personal_demo_topology" {
  command = plan

  assert {
    condition     = toset(keys(output.postgres_databases)) == toset(["ngo", "donation"]) && toset(keys(output.database_secret_arns)) == toset(["ngo", "donation"])
    error_message = "ONG e doação devem ter bancos próprios e referenciar os segredos persistentes."
  }

  assert {
    condition     = length(output.private_subnet_ids) == 2 && length(output.database_subnet_ids) == 2
    error_message = "O ambiente exige sub-redes de aplicação e banco em duas zonas."
  }

  assert {
    condition     = toset(keys(output.workload_role_arns)) == toset(["donation-service", "volunteer-service"])
    error_message = "Os workloads com acesso à AWS devem receber roles próprias."
  }

  assert {
    condition     = output.aws_region == "us-east-2" && output.eks_cluster_name == "solidarytech-personal-demo-eks"
    error_message = "O ambiente pessoal deve ter identidade e região padrão próprias."
  }
}

run "reject_open_eks_endpoint" {
  command = plan

  variables {
    eks_public_access_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.eks_public_access_cidrs]
}
