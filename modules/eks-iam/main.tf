variable "name" { type = string }

data "aws_partition" "current" {}

locals {
  roles = {
    cluster = "eks.amazonaws.com"
    nodes   = "ec2.amazonaws.com"
  }

  managed_policies = {
    cluster      = { role = "cluster", name = "AmazonEKSClusterPolicy" }
    nodes        = { role = "nodes", name = "AmazonEKSWorkerNodePolicy" }
    ecr_pull     = { role = "nodes", name = "AmazonEC2ContainerRegistryPullOnly" }
    node_network = { role = "nodes", name = "AmazonEKS_CNI_Policy" }
  }
}

resource "aws_iam_role" "eks" {
  for_each = local.roles
  name     = "${var.name}-eks-${each.key}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = each.value }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "eks" {
  for_each   = local.managed_policies
  role       = aws_iam_role.eks[each.value.role].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/${each.value.name}"
}

output "cluster_role_arn" { value = aws_iam_role.eks["cluster"].arn }
output "node_role_arn" { value = aws_iam_role.eks["nodes"].arn }
