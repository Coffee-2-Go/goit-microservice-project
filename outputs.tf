output "vpc_id" {
  description = "ID of the VPC"
  value       = module.vpc.vpc_id
}

output "ecr_repository_url" {
  description = "URL of the repository for Elastic Container Registry"
  value       = module.ecr.repository_url
}

output "s3_bucket_url" {
  description = "Regional HTTPS endpoint for the state bucket"
  value       = module.s3_backend.s3_bucket_url
}

output "s3_bucket_name" {
  description = "S3 bucket name for states"
  value       = module.s3_backend.s3_bucket_name
}

output "dynamodb_table_name" {
  description = "DynamoDB table name for state locking"
  value       = module.s3_backend.dynamodb_table_name
}

output "jenkins_release" {
  value = module.jenkins.jenkins_release_name
}

output "jenkins_namespace" {
  value = module.jenkins.jenkins_namespace
}

output "argo_cd_server_service" {
  value = module.argo_cd.argo_cd_server_service
}

output "argo_cd_admin_password_command" {
  description = "Argo CD CLI command to retrieve the initial admin password."
  value       = module.argo_cd.argo_cd_admin_password_command
}

output "eks_cluster_name" {
  value = module.eks.eks_cluster_name
}
