terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

locals {
  postgres       = var.engine == "postgres"
  engine         = var.use_aurora ? (local.postgres ? "aurora-postgresql" : "aurora-mysql") : var.engine
  port           = local.postgres ? 5432 : 3306
  default_family = local.postgres ? (var.use_aurora ? "aurora-postgresql16" : "postgres16") : (var.use_aurora ? "aurora-mysql8.0" : "mysql8.4")
  postgres_parameters = {
    max_connections = tostring(var.parameters.max_connections)
    log_statement   = var.parameters.log_statement
    work_mem        = tostring(var.parameters.work_mem)
    "rds.force_ssl" = "1"
  }
  mysql_parameters = {
    max_connections = tostring(var.parameters.max_connections)
  }
}

# Look up the actual parameter family, including AWS-specific Aurora versions.
data "aws_rds_engine_version" "selected" {
  engine                 = local.engine
  version                = var.engine_version
  parameter_group_family = var.engine_version == null ? local.default_family : null
  latest                 = var.engine_version == null
}

resource "aws_db_subnet_group" "this" {
  name       = var.identifier
  subnet_ids = var.subnet_ids
}

resource "aws_security_group" "this" {
  name_prefix = "${var.identifier}-db-"
  description = "Database traffic from the configured client security group"
  vpc_id      = var.vpc_id

  ingress {
    description     = "Application database connections"
    protocol        = "tcp"
    from_port       = local.port
    to_port         = local.port
    security_groups = [var.client_security_group_id]
  }

  lifecycle {
    create_before_destroy = true
  }
}

# MySQL max_connections is instance-scoped, including on Aurora.
resource "aws_db_parameter_group" "this" {
  count       = var.use_aurora && local.postgres ? 0 : 1
  name_prefix = "${var.identifier}-instance-"
  family      = data.aws_rds_engine_version.selected.parameter_group_family

  dynamic "parameter" {
    for_each = local.postgres ? local.postgres_parameters : merge(local.mysql_parameters, var.use_aurora ? {} : { require_secure_transport = "1" })
    content {
      name         = parameter.key
      value        = parameter.value
      apply_method = "pending-reboot"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}
