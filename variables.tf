variable "github_repo_url" {
  type        = string
  description = "Public HTTPS GitHub URL for the trusted Django source"
  validation {
    condition     = can(regex("^https://github[.]com/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+[.]git$", var.github_repo_url))
    error_message = "Use an HTTPS GitHub repository URL ending in .git without embedded credentials."
  }
}

variable "github_branch" {
  description = "Branch Jenkins polls for changes to the Django source code."
  type        = string
  default     = "final-project"
  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9_./-]*$", var.github_branch))
    error_message = "Use a simple source branch name."
  }
}

variable "gitops_repo_url" {
  type        = string
  description = "Separate GitHub repository containing charts/django-app on main"
  validation {
    condition     = can(regex("^https://github[.]com/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+[.]git$", var.gitops_repo_url)) && lower(var.gitops_repo_url) != lower(var.github_repo_url)
    error_message = "Provide a distinct HTTPS GitHub repository URL ending in .git."
  }
}

variable "private_gitops" {
  type        = bool
  default     = false
  description = "Use an externally managed read-only Argo CD repository Secret"
}

variable "use_aurora" {
  description = "Create an Aurora cluster instead of a standard RDS instance."
  type        = bool
  default     = false
}

variable "engine" {
  description = "Database engine, either postgres or mysql. The module selects the corresponding Aurora engine when enabled."
  type        = string
  default     = "postgres"
}

variable "engine_version" {
  description = "AWS engine version. Null selects the latest available release in the default family."
  type        = string
  default     = null
}

variable "instance_class" {
  description = "Instance class for the RDS instance or each Aurora member."
  type        = string
  default     = "db.r6g.large"
}

variable "multi_az" {
  description = "Enable RDS Multi-AZ or add an Aurora replica in another availability zone."
  type        = bool
  default     = true
}

variable "database" {
  description = "Database identity, storage, backup policy and tuning."
  type = object({
    identifier              = optional(string, "lesson-db")
    database_name           = optional(string, "django")
    master_username         = optional(string, "dbadmin")
    allocated_storage       = optional(number, 50)
    backup_retention_period = optional(number, 7)
    deletion_protection     = optional(bool, true)
    parameters = optional(object({
      max_connections = optional(number)
      log_statement   = optional(string)
      work_mem        = optional(number)
    }), {})
  })
  default = {}
}
