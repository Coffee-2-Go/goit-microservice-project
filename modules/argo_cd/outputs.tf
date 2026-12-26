output "argo_cd_server_service" {
  value = "argocd-server.${var.namespace}.svc.cluster.local"
}

output "argo_cd_admin_password_command" {
  description = "Run this Argo CD CLI command to retrieve the initial admin password."
  value       = "argocd admin initial-password -n ${var.namespace}"
}
