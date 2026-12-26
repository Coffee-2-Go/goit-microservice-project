variable "identifier" {
  description = "Unique lowercase name for this database and its supporting resources."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,46}[a-z0-9]$", var.identifier)) && !strcontains(var.identifier, "--")
    error_message = "Use 2-48 lowercase letters, digits or single internal hyphens, starting with a letter."
  }
}

variable "vpc_id" {
  description = "VPC containing the database and client security groups."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnet IDs in at least two availability zones."
  type        = list(string)
  validation {
    condition     = length(distinct(var.subnet_ids)) >= 2
    error_message = "Provide at least two distinct private subnets."
  }
}

variable "client_security_group_id" {
  description = "Security group whose members can reach the database port."
  type        = string
}

variable "use_aurora" {
  description = "Create an Aurora cluster instead of a standard RDS instance."
  type        = bool
  default     = false
}

variable "engine" {
  description = "Database dialect. The module supplies the Aurora prefix."
  type        = string
  default     = "postgres"
  validation {
    condition     = contains(["postgres", "mysql"], var.engine)
    error_message = "Choose postgres or mysql."
  }
}

variable "engine_version" {
  description = "AWS engine version. Null selects the latest available release in the default family."
  type        = string
  default     = null
  validation {
    condition     = var.engine_version == null ? true : trimspace(var.engine_version) != ""
    error_message = "Provide a version or use null."
  }
}

variable "instance_class" {
  description = "Instance class for the RDS instance or each Aurora member."
  type        = string
  default     = "db.r6g.large"
  validation {
    condition     = startswith(var.instance_class, "db.") && var.instance_class != "db.serverless"
    error_message = "Select a provisioned db.* instance class."
  }
}

variable "multi_az" {
  description = "Enable RDS Multi-AZ or add an Aurora replica in another zone."
  type        = bool
  default     = true
}

variable "database_name" {
  description = "Initial application database."
  type        = string
  default     = "django"
  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9]{0,62}$", var.database_name))
    error_message = "Use up to 63 letters and digits, beginning with a letter."
  }
}

variable "master_username" {
  description = "Administrator login. RDS generates and manages its password."
  type        = string
  default     = "dbadmin"
  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9_]{0,15}$", var.master_username))
    error_message = "Use 1-16 letters, digits or underscores, starting with a letter."
  }
}

variable "allocated_storage" {
  description = "Standard RDS gp3 storage in GiB. Aurora manages its own storage."
  type        = number
  default     = 50
  validation {
    condition     = var.allocated_storage >= 20 && var.allocated_storage <= 65536 && floor(var.allocated_storage) == var.allocated_storage
    error_message = "Storage must be an integer from 20 to 65536 GiB."
  }
}

variable "parameters" {
  description = "Connection limit and PostgreSQL statement logging and per-operation memory in KiB."
  type = object({
    max_connections = optional(number, 150)
    log_statement   = optional(string, "none")
    work_mem        = optional(number, 4096)
  })
  default = {}
  validation {
    condition = (
      var.parameters.max_connections >= 1 && floor(var.parameters.max_connections) == var.parameters.max_connections &&
      contains(["none", "ddl", "mod", "all"], var.parameters.log_statement) &&
      var.parameters.work_mem >= 64 && floor(var.parameters.work_mem) == var.parameters.work_mem
    )
    error_message = "Use a positive integer connection count, none/ddl/mod/all logging and integer work_mem of at least 64 KiB."
  }
}

variable "backup_retention_period" {
  description = "Number of days to retain automated backups."
  type        = number
  default     = 7
  validation {
    condition     = var.backup_retention_period >= 1 && var.backup_retention_period <= 35 && floor(var.backup_retention_period) == var.backup_retention_period
    error_message = "Choose 1-35 whole days."
  }
}

variable "deletion_protection" {
  description = "Block database deletion in AWS until explicitly disabled."
  type        = bool
  default     = true
}
