variable "storage_class" {
  description = "EBS CSI storage class for Prometheus time series."
  type        = string
}

resource "helm_release" "monitoring" {
  name             = "monitoring"
  namespace        = "monitoring"
  create_namespace = true
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = "96.11.0"
  timeout          = 1200

  values = [file("${path.module}/values.yaml")]

  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.storageClassName"
    value = var.storage_class
  }
}
