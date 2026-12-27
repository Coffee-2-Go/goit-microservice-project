terraform {
  required_version = ">= 1.9"
  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.13.1"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
}

variable "state_bucket" {
  description = "Globally unique bucket name, also passed to terraform init"
  type        = string
}

# Connecting the S3 and DynamoDB module
module "s3_backend" {
  source      = "./modules/s3-backend" # Path to the module
  bucket_name = var.state_bucket
  table_name  = "terraform-locks" # DynamoDB name
}

# Connecting the VPC module
module "vpc" {
  source             = "./modules/vpc"                                     # Path to VPC module
  vpc_cidr_block     = "10.0.0.0/16"                                       # CIDR block for VPC
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]       # Public subnets
  private_subnets    = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]       # Private subnets
  availability_zones = ["eu-central-1a", "eu-central-1b", "eu-central-1c"] # Availability zones
  vpc_name           = "lesson-5-vpc"                                      # VPC name
}

# Connecting the ECR module
module "ecr" {
  source       = "./modules/ecr" # Path to ECR module
  ecr_name     = "lesson-5-ecr"  # ECR name
  scan_on_push = true            # Enable image scan on push
}

# Connecting the Kubernetes module
module "eks" {
  source        = "./modules/eks"           # Path to EKS module
  cluster_name  = "lesson-7-eks-cluster"    # Cluster name
  subnet_ids    = module.vpc.public_subnets # Subnet IDs
  instance_type = "t3.medium"               # Instance type
  desired_size  = 3                         # Initial capacity for CI, Django and monitoring
  max_size      = 6                         # Maximum number of nodes
  min_size      = 2                         # Minimum number of nodes
}

module "rds" {
  source                   = "./modules/rds"
  identifier               = var.database.identifier
  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  client_security_group_id = module.eks.cluster_security_group_id
  use_aurora               = var.use_aurora
  engine                   = var.engine
  engine_version           = var.engine_version
  instance_class           = var.instance_class
  multi_az                 = var.multi_az
  database_name            = var.database.database_name
  master_username          = var.database.master_username
  allocated_storage        = var.database.allocated_storage
  backup_retention_period  = var.database.backup_retention_period
  deletion_protection      = var.database.deletion_protection
  parameters               = var.database.parameters
}

provider "kubernetes" {
  host                   = module.eks.eks_cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_ca)
  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--region", "eu-central-1", "--cluster-name", module.eks.eks_cluster_name]
  }
}

provider "helm" {
  kubernetes {
    host                   = module.eks.eks_cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_ca)
    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--region", "eu-central-1", "--cluster-name", module.eks.eks_cluster_name]
    }
  }
}

module "jenkins" {
  source            = "./modules/jenkins"
  cluster_name      = module.eks.eks_cluster_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  ecr_url           = module.ecr.repository_url
  ecr_arn           = module.ecr.repository_arn
  github_repo_url   = var.github_repo_url
  github_branch     = var.github_branch
  gitops_repo_url   = var.gitops_repo_url
  depends_on        = [module.eks]
}

module "argo_cd" {
  source          = "./modules/argo_cd"
  private_gitops  = var.private_gitops
  gitops_repo_url = var.gitops_repo_url
  ecr_url         = module.ecr.repository_url
  depends_on      = [module.eks]
}

module "monitoring" {
  source        = "./modules/monitoring"
  storage_class = module.jenkins.storage_class
  depends_on    = [module.eks]
}
