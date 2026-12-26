resource "aws_db_instance" "this" {
  count = var.use_aurora ? 0 : 1

  identifier        = var.identifier
  engine            = local.engine
  engine_version    = data.aws_rds_engine_version.selected.version_actual
  instance_class    = var.instance_class
  multi_az          = var.multi_az
  allocated_storage = var.allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name                     = var.database_name
  username                    = var.master_username
  manage_master_user_password = true
  port                        = local.port
  db_subnet_group_name        = aws_db_subnet_group.this.name
  vpc_security_group_ids      = [aws_security_group.this.id]
  publicly_accessible         = false
  parameter_group_name        = aws_db_parameter_group.this[0].name

  backup_retention_period   = var.backup_retention_period
  deletion_protection       = var.deletion_protection
  copy_tags_to_snapshot     = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${var.identifier}-rds-final"
}
