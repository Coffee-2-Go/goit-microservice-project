output "endpoint" {
  description = "Writer hostname without the port."
  value       = var.use_aurora ? aws_rds_cluster.this[0].endpoint : aws_db_instance.this[0].address
  depends_on  = [aws_rds_cluster_instance.writer]
}

output "port" {
  value = local.port
}

output "database_name" {
  value = var.database_name
}

output "security_group_id" {
  value = aws_security_group.this.id
}

output "master_secret_arn" {
  description = "Reference to the RDS-managed administrator secret, never the password."
  value       = var.use_aurora ? aws_rds_cluster.this[0].master_user_secret[0].secret_arn : aws_db_instance.this[0].master_user_secret[0].secret_arn
}

output "engine_version" {
  value = data.aws_rds_engine_version.selected.version_actual
}
