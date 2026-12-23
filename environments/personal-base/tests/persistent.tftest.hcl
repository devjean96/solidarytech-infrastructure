mock_provider "aws" {}

variables {
  aws_account_id = "123456789012"
}

run "persistent_resources" {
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
    condition     = toset(keys(output.database_secret_arns)) == toset(["ngo", "donation"])
    error_message = "Os segredos de ONG e doação pertencem ao state persistente."
  }
}
