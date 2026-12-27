output "jenkins_release_name" {
  value = helm_release.jenkins.name
}

output "jenkins_namespace" {
  value = helm_release.jenkins.namespace
}

output "storage_class" {
  description = "Encrypted gp3 storage class shared with Prometheus."
  value       = kubernetes_storage_class_v1.ebs_sc.metadata[0].name
}
