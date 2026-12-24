output "argo_cd_server_service" {
  value = "argocd-server.${var.namespace}.svc.cluster.local"
}
