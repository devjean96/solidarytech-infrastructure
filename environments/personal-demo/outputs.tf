output "aws_region" { value = var.aws_region }
output "aws_account_id" { value = var.aws_account_id }
output "vpc_id" { value = module.networking.vpc_id }
output "private_subnet_ids" { value = module.networking.private_subnet_ids }
output "database_subnet_ids" { value = module.networking.database_subnet_ids }
output "eks_cluster_name" { value = module.eks.name }
output "eks_cluster_endpoint" { value = module.eks.endpoint }
output "workload_namespace" { value = local.name }
output "volunteers_table_name" { value = module.volunteers.name }
output "volunteers_table_arn" { value = module.volunteers.arn }
output "donation_events_queue_url" { value = module.donation_events.url }
output "donation_events_queue_arn" { value = module.donation_events.arn }
output "donation_events_dlq_url" { value = module.donation_events.dlq_url }
output "postgres_databases" { value = module.postgres.databases }
output "database_secret_arns" {
  value = { for name, secret in data.aws_secretsmanager_secret.database : name => secret.arn }
}
output "workload_role_arns" { value = module.workload_irsa.role_arns }
