variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "aws_account_id" {
  type        = string
  description = "Conta AWS autorizada para o ambiente homolog."

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "Informe o ID AWS de 12 algarismos."
  }
}

variable "lab_role_arn" {
  type        = string
  default     = null
  description = "Role existente. O valor padrão é role/LabRole na conta do ambiente."
}

variable "eks_cluster_role_arn" {
  type    = string
  default = null
}

variable "eks_node_role_arn" {
  type    = string
  default = null
}

variable "availability_zones" {
  type        = list(string)
  default     = null
  description = "Duas zonas distintas. Por padrão, seleciona duas AZs disponíveis na região."

  validation {
    condition     = var.availability_zones == null ? true : length(distinct(var.availability_zones)) == 2 && length(var.availability_zones) == 2
    error_message = "Informe duas zonas de disponibilidade distintas."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && try(tonumber(split("/", var.vpc_cidr)[1]) >= 16 && tonumber(split("/", var.vpc_cidr)[1]) <= 20, false)
    error_message = "Informe um CIDR IPv4 com prefixo entre /16 e /20."
  }
}

variable "kubernetes_version" {
  type    = string
  default = "1.35"
}

variable "eks_public_access_cidrs" {
  type        = list(string)
  default     = []
  description = "CIDRs autorizados para acesso público à API. A lista vazia mantém o endpoint privado."

  validation {
    condition     = alltrue([for cidr in var.eks_public_access_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) > 0, false)])
    error_message = "Informe CIDRs IPv4 restritos ou deixe a lista vazia."
  }
}

variable "eks_admin_principal_arns" {
  type        = set(string)
  default     = []
  description = "ARNs IAM estáveis com acesso administrativo. Use ARNs IAM de roles/usuários, sem ARNs STS."
}

variable "node_instance_types" {
  type    = list(string)
  default = ["t3.medium"]
}

variable "node_count" {
  type    = number
  default = 2

  validation {
    condition     = var.node_count >= 1 && floor(var.node_count) == var.node_count
    error_message = "Informe pelo menos um nó, usando um número inteiro."
  }
}

variable "postgres_version" {
  type    = string
  default = "17"
}

variable "postgres_instance_class" {
  type    = string
  default = "db.t3.micro"
}

variable "postgres_multi_az" {
  type    = bool
  default = false
}

variable "deletion_protection" {
  type        = bool
  default     = true
  description = "Ativa proteção contra exclusão dos bancos RDS e da tabela DynamoDB."
}
