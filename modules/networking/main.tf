variable "name" { type = string }
variable "cidr" { type = string }
variable "availability_zones" { type = list(string) }

locals {
  subnet_ranges = {
    public   = [for index in range(length(var.availability_zones)) : cidrsubnet(var.cidr, 8, index)]
    private  = [for index in range(length(var.availability_zones)) : cidrsubnet(var.cidr, 4, index + 1)]
    database = [for index in range(length(var.availability_zones)) : cidrsubnet(var.cidr, 8, index + 2)]
  }

  subnets = merge([
    for tier, cidrs in local.subnet_ranges : {
      for index, cidr in cidrs :
      "${tier}-${index + 1}" => { tier = tier, cidr = cidr, az = var.availability_zones[index] }
    }
  ]...)
}

resource "aws_vpc" "this" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.name}-vpc" }
}

resource "aws_subnet" "this" {
  for_each = local.subnets

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.value.az
  cidr_block              = each.value.cidr
  map_public_ip_on_launch = false

  tags = merge(
    { Name = "${var.name}-${each.key}" },
    each.value.tier == "public" ? { "kubernetes.io/role/elb" = "1" } : {},
    each.value.tier == "private" ? { "kubernetes.io/role/internal-elb" = "1" } : {}
  )
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.name}-nat" }
}

resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.this["public-1"].id
  tags          = { Name = "${var.name}-nat" }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route_table" "this" {
  for_each = local.subnet_ranges
  vpc_id   = aws_vpc.this.id
  tags     = { Name = "${var.name}-${each.key}" }
}

resource "aws_route" "public" {
  route_table_id         = aws_route_table.this["public"].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route" "private" {
  route_table_id         = aws_route_table.this["private"].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this.id
}

resource "aws_route_table_association" "this" {
  for_each       = local.subnets
  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.this[each.value.tier].id
}

output "vpc_id" { value = aws_vpc.this.id }
output "private_subnet_ids" {
  value = [for key, subnet in aws_subnet.this : subnet.id if local.subnets[key].tier == "private"]
}
output "database_subnet_ids" {
  value = [for key, subnet in aws_subnet.this : subnet.id if local.subnets[key].tier == "database"]
}
