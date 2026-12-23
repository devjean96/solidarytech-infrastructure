data "aws_availability_zones" "available" {
  count = var.availability_zones == null ? 1 : 0
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  name               = "solidarytech-personal-demo"
  availability_zones = var.availability_zones == null ? slice(sort(data.aws_availability_zones.available[0].names), 0, 2) : var.availability_zones

  databases = {
    ngo      = "ngo"
    donation = "donation"
  }
}

module "networking" {
  source             = "../../modules/networking"
  name               = local.name
  cidr               = var.vpc_cidr
  availability_zones = local.availability_zones
}

module "eks_iam" {
  source = "../../modules/eks-iam"
  name   = local.name
}

module "eks" {
  source               = "../../modules/eks"
  name                 = "${local.name}-eks"
  cluster_role_arn     = module.eks_iam.cluster_role_arn
  node_role_arn        = module.eks_iam.node_role_arn
  subnet_ids           = module.networking.private_subnet_ids
  kubernetes_version   = var.kubernetes_version
  public_access_cidrs  = var.eks_public_access_cidrs
  admin_principal_arns = var.eks_admin_principal_arns
  node_instance_types  = var.node_instance_types
  node_count           = var.node_count

  depends_on = [module.networking, module.eks_iam]
}

module "postgres" {
  source                 = "../../modules/rds"
  name                   = local.name
  vpc_id                 = module.networking.vpc_id
  subnet_ids             = module.networking.database_subnet_ids
  node_security_group_id = module.eks.node_security_group_id
  databases              = local.databases
  engine_version         = var.postgres_version
  instance_class         = var.postgres_instance_class
  multi_az               = var.postgres_multi_az
  deletion_protection    = false
  skip_final_snapshot    = true
}

module "volunteers" {
  source              = "../../modules/dynamodb"
  name                = "${local.name}-volunteers"
  deletion_protection = false
}

module "donation_events" {
  source = "../../modules/sqs"
  name   = "${local.name}-donation-events"
}

data "aws_secretsmanager_secret" "database" {
  for_each = local.databases
  name     = "${local.name}/${each.key}-service/database"
}

module "workload_irsa" {
  source           = "../../modules/workload-irsa"
  name             = local.name
  namespace        = local.name
  issuer_url       = module.eks.oidc_issuer_url
  donation_queue   = module.donation_events.arn
  volunteers_table = module.volunteers.arn
}
