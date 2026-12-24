variable "github_repo_url" {
  type        = string
  description = "Public HTTPS GitHub URL for the trusted Django source"
  validation {
    condition     = can(regex("^https://github[.]com/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+[.]git$", var.github_repo_url))
    error_message = "Use an HTTPS GitHub repository URL ending in .git without embedded credentials."
  }
}

variable "github_branch" {
  type    = string
  default = "lesson-4"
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
