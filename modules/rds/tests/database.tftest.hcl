mock_provider "aws" {
  mock_data "aws_rds_engine_version" {
    defaults = {
      version_actual         = "16.6"
      parameter_group_family = "postgres16"
    }
  }
}

variables {
  identifier               = "test-database"
  vpc_id                   = "vpc-0123456789abcdef0"
  subnet_ids               = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
  client_security_group_id = "sg-0123456789abcdef0"
}

run "standard_postgres" {
  command = plan
  assert {
    condition = (
      length(aws_db_instance.this) == 1 && length(aws_rds_cluster.this) == 0 &&
      aws_db_instance.this[0].engine == "postgres" && aws_db_instance.this[0].multi_az &&
      !aws_db_instance.this[0].publicly_accessible && aws_db_instance.this[0].storage_encrypted &&
      aws_db_instance.this[0].manage_master_user_password && aws_db_instance.this[0].deletion_protection &&
      one(aws_security_group.this.ingress).from_port == 5432 &&
      contains(one(aws_security_group.this.ingress).security_groups, var.client_security_group_id) &&
      alltrue([for k in ["max_connections", "log_statement", "work_mem"] : contains([for p in aws_db_parameter_group.this[0].parameter : p.name], k)])
    )
    error_message = "Expected private, protected Multi-AZ RDS PostgreSQL with PostgreSQL parameters."
  }
}

run "standard_mysql" {
  command = plan
  variables {
    engine     = "mysql"
    multi_az   = false
    parameters = { max_connections = 200 }
  }
  assert {
    condition = (
      aws_db_instance.this[0].engine == "mysql" && !aws_db_instance.this[0].multi_az &&
      output.port == 3306 && length(aws_rds_cluster.this) == 0 &&
      local.default_family == "mysql8.4" &&
      { for p in aws_db_parameter_group.this[0].parameter : p.name => p.value } == { max_connections = "200", require_secure_transport = "1" }
    )
    error_message = "Expected MySQL settings only."
  }
}

run "aurora_postgres" {
  command = plan
  variables {
    use_aurora     = true
    engine_version = "16.6"
  }
  override_data {
    target = data.aws_subnet.selected[0]
    values = { availability_zone = "eu-central-1a" }
  }
  override_data {
    target = data.aws_subnet.selected[1]
    values = { availability_zone = "eu-central-1b" }
  }
  override_data {
    target = data.aws_rds_engine_version.selected
    values = { parameter_group_family = "aurora-postgresql16", version_actual = "16.6" }
  }
  assert {
    condition = (
      length(aws_db_instance.this) == 0 && length(aws_rds_cluster.this) == 1 &&
      aws_rds_cluster.this[0].engine == "aurora-postgresql" &&
      aws_rds_cluster.this[0].storage_encrypted && aws_rds_cluster.this[0].manage_master_user_password &&
      aws_rds_cluster_instance.writer[0].availability_zone != aws_rds_cluster_instance.reader[0].availability_zone &&
      aws_rds_cluster_parameter_group.this[0].family == "aurora-postgresql16" &&
      length(aws_db_parameter_group.this) == 0
    )
    error_message = "Expected an Aurora PostgreSQL cluster with a writer and a separate-zone reader."
  }
}

run "aurora_mysql" {
  command = plan
  variables {
    use_aurora = true
    engine     = "mysql"
    multi_az   = false
  }
  assert {
    condition = (
      length(aws_db_instance.this) == 0 && aws_rds_cluster.this[0].engine == "aurora-mysql" &&
      length(aws_rds_cluster_instance.writer) == 1 && length(aws_rds_cluster_instance.reader) == 0 &&
      one(aws_db_parameter_group.this[0].parameter).name == "max_connections" &&
      one(aws_rds_cluster_parameter_group.this[0].parameter).name == "require_secure_transport"
    )
    error_message = "Expected only an Aurora MySQL writer with instance and cluster parameters."
  }
}

run "invalid_engine" {
  command = plan
  variables { engine = "mariadb" }
  expect_failures = [var.engine]
}
