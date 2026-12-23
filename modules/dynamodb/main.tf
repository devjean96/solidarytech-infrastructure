variable "name" { type = string }
variable "deletion_protection" { type = bool }

resource "aws_dynamodb_table" "volunteers" {
  name                        = var.name
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "volunteer_id"
  deletion_protection_enabled = var.deletion_protection

  attribute {
    name = "volunteer_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

output "name" { value = aws_dynamodb_table.volunteers.name }
output "arn" { value = aws_dynamodb_table.volunteers.arn }
