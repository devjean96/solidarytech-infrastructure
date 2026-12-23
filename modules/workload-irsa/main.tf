variable "name" { type = string }
variable "namespace" { type = string }
variable "issuer_url" { type = string }
variable "donation_queue" { type = string }
variable "volunteers_table" { type = string }

locals {
  issuer = trimprefix(var.issuer_url, "https://")
  workloads = {
    donation-service = {
      actions  = ["sqs:SendMessage"]
      resource = var.donation_queue
    }
    volunteer-service = {
      actions  = ["dynamodb:PutItem", "dynamodb:Scan"]
      resource = var.volunteers_table
    }
  }
}

resource "aws_iam_openid_connect_provider" "eks" {
  url            = var.issuer_url
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "workload" {
  for_each = local.workloads
  name     = "${var.name}-${each.key}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.eks.arn }
      Condition = {
        StringEquals = {
          "${local.issuer}:aud" = "sts.amazonaws.com"
          "${local.issuer}:sub" = "system:serviceaccount:${var.namespace}:${each.key}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "workload" {
  for_each = local.workloads
  name     = "access-workload-resource"
  role     = aws_iam_role.workload[each.key].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = each.value.actions
      Resource = each.value.resource
    }]
  })
}

output "role_arns" {
  value = { for workload, role in aws_iam_role.workload : workload => role.arn }
}
