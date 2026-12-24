variable "name" {
  description = "Helm release name"
  type        = string
  default     = "argo-cd"
}

variable "namespace" {
  description = "K8s namespace for Argo CD"
  type        = string
  default     = "argocd"
}

variable "chart_version" {
  description = "Argo CD Chart Version"
  type        = string
  default     = "10.20.13"
}

variable "gitops_repo_url" {
  type = string
}

variable "ecr_url" {
  type = string
}

variable "private_gitops" {
  type = bool
}
