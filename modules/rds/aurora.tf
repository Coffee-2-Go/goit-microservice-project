resource "aws_rds_cluster_parameter_group" "this" {
  count       = var.use_aurora ? 1 : 0
  name_prefix = "${var.identifier}-cluster-"
  family      = data.aws_rds_engine_version.selected.parameter_group_family

  dynamic "parameter" {
    for_each = local.postgres ? local.postgres_parameters : { require_secure_transport = "1" }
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

resource "aws_rds_cluster" "this" {
  count = var.use_aurora ? 1 : 0

  cluster_identifier              = var.identifier
  engine                          = local.engine
  engine_version                  = data.aws_rds_engine_version.selected.version_actual
  storage_encrypted               = true
  database_name                   = var.database_name
  master_username                 = var.master_username
  manage_master_user_password     = true
  port                            = local.port
  db_subnet_group_name            = aws_db_subnet_group.this.name
  vpc_security_group_ids          = [aws_security_group.this.id]
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.this[0].name

  backup_retention_period   = var.backup_retention_period
  deletion_protection       = var.deletion_protection
  copy_tags_to_snapshot     = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${var.identifier}-aurora-final"
}

data "aws_subnet" "selected" {
  count = var.use_aurora ? length(var.subnet_ids) : 0
  id    = var.subnet_ids[count.index]
}

locals {
  zones = distinct(data.aws_subnet.selected[*].availability_zone)
}

# The first instance becomes the initial writer. Use the cluster endpoint after failover.
resource "aws_rds_cluster_instance" "writer" {
  count                   = var.use_aurora ? 1 : 0
  identifier              = "${var.identifier}-1"
  cluster_identifier      = aws_rds_cluster.this[0].id
  engine                  = local.engine
  engine_version          = aws_rds_cluster.this[0].engine_version
  instance_class          = var.instance_class
  db_subnet_group_name    = aws_db_subnet_group.this.name
  db_parameter_group_name = local.postgres ? null : aws_db_parameter_group.this[0].name
  publicly_accessible     = false
  availability_zone       = local.zones[0]
}

resource "aws_rds_cluster_instance" "reader" {
  count                   = var.use_aurora && var.multi_az ? 1 : 0
  identifier              = "${var.identifier}-2"
  cluster_identifier      = aws_rds_cluster.this[0].id
  engine                  = local.engine
  engine_version          = aws_rds_cluster.this[0].engine_version
  instance_class          = var.instance_class
  db_subnet_group_name    = aws_db_subnet_group.this.name
  db_parameter_group_name = local.postgres ? null : aws_db_parameter_group.this[0].name
  publicly_accessible     = false
  availability_zone       = try(local.zones[1], null)
  lifecycle {
    precondition {
      condition     = length(local.zones) >= 2
      error_message = "Aurora Multi-AZ requires subnets in at least two availability zones."
    }
  }
  depends_on = [aws_rds_cluster_instance.writer]
}
