data "aws_availability_zones" "available" {
  count = var.availability_zones == null ? 1 : 0
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  name               = "solidarytech-homolog"
  availability_zones = var.availability_zones == null ? slice(sort(data.aws_availability_zones.available[0].names), 0, 2) : var.availability_zones
  lab_role_arn       = coalesce(var.lab_role_arn, "arn:aws:iam::${var.aws_account_id}:role/LabRole")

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

module "eks" {
  source               = "../../modules/eks"
  name                 = "${local.name}-eks"
  cluster_role_arn     = coalesce(var.eks_cluster_role_arn, local.lab_role_arn)
  node_role_arn        = coalesce(var.eks_node_role_arn, local.lab_role_arn)
  subnet_ids           = module.networking.private_subnet_ids
  kubernetes_version   = var.kubernetes_version
  public_access_cidrs  = var.eks_public_access_cidrs
  admin_principal_arns = var.eks_admin_principal_arns
  node_instance_types  = var.node_instance_types
  node_count           = var.node_count

  depends_on = [module.networking]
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
  deletion_protection    = var.deletion_protection
}

module "volunteers" {
  source              = "../../modules/dynamodb"
  name                = "${local.name}-volunteers"
  deletion_protection = var.deletion_protection
}

module "donation_events" {
  source = "../../modules/sqs"
  name   = "${local.name}-donation-events"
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
  name     = local.name
  services = toset(keys(local.databases))
}
