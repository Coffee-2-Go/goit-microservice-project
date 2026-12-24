resource "helm_release" "argo_cd" {
  name       = var.name
  namespace  = var.namespace
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.chart_version

  values = [
    file("${path.module}/values.yaml")
  ]

  create_namespace = true
}

resource "helm_release" "argo_apps" {
  name      = "${var.name}-apps"
  chart     = "${path.module}/charts"
  namespace = var.namespace
  values = [yamlencode({
    repoURL                  = var.gitops_repo_url
    imageRepository          = var.ecr_url
    registerPublicRepository = !var.private_gitops
  })]
  depends_on = [helm_release.argo_cd]
}
