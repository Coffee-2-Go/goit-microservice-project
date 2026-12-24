variable "cluster_name" {
  description = "Kubernetes cluster name"
  type        = string
}

variable "oidc_provider_arn" {
  description = "OIDC provider ARN"
  type        = string
}

variable "oidc_provider_url" {
  description = "OIDC provider URL"
  type        = string
}

variable "github_repo_url" {
  type = string
}

variable "github_branch" {
  type = string
}

variable "gitops_repo_url" {
  type = string
}

variable "ecr_url" {
  type = string
}

variable "ecr_arn" {
  type = string
}
