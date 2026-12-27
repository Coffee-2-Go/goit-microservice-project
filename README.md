# Final project - Django on AWS with CI/CD and monitoring

Run commands from this branch's repository root in PowerShell. See [TASK.md](TASK.md) for the assignment. Provisioning, the first build and subsequent updates require real infrastructure and can incur AWS charges.

Terraform provisions a VPC, EKS, ECR and a private database. Jenkins builds Django images, Argo CD reconciles the Helm deployment, and Prometheus and Grafana show cluster and workload health.

| Start here | Purpose |
| --- | --- |
| [Django](Django/) | Application, Dockerfile, Compose environment and Jenkinsfile |
| [Local run](#run-django-locally) | Check the application with PostgreSQL before provisioning AWS |
| [AWS preparation](#one-time-preparation) | Configure repositories, AWS identity and Terraform inputs |
| [Deployment](#terraform-and-cluster-access) | Initialize the backend, provision the cluster and database, then install the Helm releases |
| [Verification](#verify-and-operate) | Check workloads, open the three dashboards and verify metrics |
| [Database module](#database-module) | Select RDS or Aurora and review database settings |

## Run Django locally

Start Docker with Linux containers and Compose v2. Create an ignored `Django/.env` with two independent, nonempty values, `SECRET_KEY` and `POSTGRES_PASSWORD`, one per line. Use local credentials only. Compose supplies the database name, user and host. The password must match the one used when the PostgreSQL volume was initialized.

```powershell
docker compose -f Django/docker-compose.yaml config --quiet
docker compose -f Django/docker-compose.yaml up --build -d
docker compose -f Django/docker-compose.yaml ps
docker compose -f Django/docker-compose.yaml exec web python manage.py migrate --check
Invoke-RestMethod http://localhost:8000/
docker compose -f Django/docker-compose.yaml down
```

Wait for Gunicorn to start before checking the home page. Expect `Django is running.`. Compose waits for PostgreSQL, runs migrations and collects static files. WhiteNoise serves static assets. Only the web service publishes a host port, bound to localhost. The database volume survives `down`.

## How a change reaches EKS

```mermaid
flowchart TD
    Source["Django/app · final-project"] -->|Jenkins polls for commits| Jenkins["Jenkins · Kaniko and Git agent"]
    Jenkins -->|1. Push image tagged with commit SHA| ECR["Amazon ECR"]
    Jenkins -->|2. Update image.tag in values.yaml| GitOps["GitOps repository · main"]
    GitOps -->|Argo CD tracks the Helm chart| Argo["Argo CD"]
    Argo -->|Sync config, run migrations, roll out Django| EKS["Amazon EKS · django namespace"]
    ECR -->|EKS pulls the tagged image| EKS
    EKS -->|Private TLS connection| DB["RDS or Aurora PostgreSQL"]
    EKS -->|Kubernetes and node metrics| Prometheus
    Prometheus -->|PromQL queries| Grafana
```

1. Terraform installs Jenkins and its Job DSL configuration from [modules/jenkins](modules/jenkins). The job embeds [Django/Jenkinsfile](Django/Jenkinsfile) from this branch. Run Terraform again after editing the pipeline.
2. Jenkins queues the initial build and polls the trusted `final-project` branch every five minutes. Kaniko builds [Django/Dockerfile](Django/Dockerfile) using `Django/` as context on an ephemeral Kubernetes agent. Its service account assumes an IAM role for the project's ECR repository.
3. After the push, the Git container changes only `image.tag` in the separate GitOps repository's `charts/django-app/values.yaml`. The tag is the source commit SHA. An unchanged tag skips the commit. The job pushes to `main` without force. If another push wins the race, rerun the build.
4. Terraform installs Argo CD and the [Application chart](modules/argo_cd/charts). Argo CD tracks the same GitOps path on `main`, supplies the ECR repository from Terraform and automatically syncs Django in the `django` namespace with pruning and self-healing. Terraform does not install a second Django release.
5. The Django ConfigMap syncs first. A [migration Job](charts/django-app/templates/migrate.yaml) runs before the Deployment. A failed migration blocks rollout. Use backward-compatible migrations. The Service forwards port 80 to Gunicorn on 8000. Metrics Server supplies CPU metrics for 2-6 pods at a 70% target.

## One-time preparation

Install Terraform 1.14, AWS CLI v2, kubectl, Git and Helm 3. Use a temporary AWS profile with permission to manage the backend, network, ECR, EKS, EBS, RDS, Secrets Manager and IAM roles, including passing roles. Sign in through your organization's AWS access portal and choose the correct account and role. Configure the profile once with `aws configure sso --profile lessons`. Supply the portal URL and Identity Center region from your administrator. The infrastructure runs in Frankfurt.

```powershell
$env:AWS_PROFILE = "lessons"
aws sso login --profile lessons
aws sts get-caller-identity
if (!(Test-Path terraform.tfvars)) { Copy-Item terraform.tfvars.example terraform.tfvars }
```

Check the account and role before proceeding. Edit the ignored `terraform.tfvars` once. Use HTTPS GitHub URLs ending in `.git`, without credentials.

- `state_bucket` must match the lesson 5/7 bucket exactly for an existing environment.
- `github_repo_url` points to the source repository. Set `github_branch = "final-project"` in existing local variable files. Before the first build, confirm that the remote branch contains `Django/Dockerfile` and `Django/app/manage.py`. The default checkout assumes public read access. Only build trusted branches because the Dockerfile runs with ECR push access.
- `gitops_repo_url` points to a **different repository** with an initialized `main` branch. Grant a dedicated Jenkins identity Contents read/write on that repository only. Its branch rules must permit the bot's direct pushes. For a private repository set `private_gitops = true` and supply Argo CD with separate read-only credentials below.

## Terraform and cluster access

New clusters request three `t3.medium` workers for CI, monitoring and application pods. Existing groups ignore changes to desired size. Check node capacity separately when upgrading. The [monitoring module](modules/monitoring) uses the EBS CSI driver and the same encrypted gp3 storage class as Jenkins. Before installing, check for existing Prometheus Operator CRDs or releases that might conflict.

The S3 backend deliberately retains `lesson-5/terraform.tfstate` and DynamoDB locking. Use the same default workspace. Stop applying older branches against this state because their configurations omit later resources. The versioned AES256 bucket blocks public access and has `prevent_destroy`. Removing its configuration or deleting it through AWS bypasses that Terraform safeguard.

**New environments only** - Temporarily comment out the entire block in `backend.tf`. Run `terraform init`, then `terraform plan "-target=module.s3_backend" -out=tfplan`. Review the plan before `terraform apply tfplan`. Restore the block and run `terraform init -migrate-state "-backend-config=bucket=$bucket"` with `$bucket` set to the exact bucket name. Confirm the destination before copying state. Preserve local backups securely.

For an existing backend skip the bootstrap. Verify the expected VPC, ECR and cluster state before applying. Stop on unexpected replacement or missing state. If migrating an existing manual Helm deployment, back up application data and coordinate removal of the old Helm release before Argo CD takes ownership. Never have two controllers managing the same objects.

```powershell
$bucket = Read-Host "Exact state_bucket from terraform.tfvars"
terraform init "-backend-config=bucket=$bucket"
terraform validate
terraform state list
terraform plan "-target=module.s3_backend" "-target=module.vpc" "-target=module.ecr" "-target=module.eks" "-target=module.rds" -out=tfplan
```

Review each saved plan before applying. Applying it executes immediately. The first stage prepares the database and cluster before the Helm and Kubernetes providers connect. The VPC retains three public and three private subnets and a shared NAT gateway. EKS uses public subnets. Its public API has no CIDR restriction. Restrict access to trusted networks before production use. Review existing Metrics Server, OIDC and EBS CSI installations before adding Terraform-managed versions.

```powershell
terraform apply tfplan
aws eks update-kubeconfig --region eu-central-1 --name lesson-7-eks-cluster
kubectl config current-context
kubectl get nodes
terraform plan "-target=module.jenkins.kubernetes_namespace_v1.jenkins" -out=tfplan
```

After reviewing, run `terraform apply tfplan` to prepare the Jenkins namespace. Use the cluster creator role or an authorized EKS access entry. If the namespace is already managed elsewhere, reconcile ownership before applying.

## Connect Django to PostgreSQL

After the first infrastructure apply, read the connection settings from the root module.

```powershell
terraform output -raw db_endpoint
terraform output db_port
terraform output -raw db_name
terraform output -raw db_engine_version
terraform output -raw db_master_secret_arn
```

These map to the module outputs `endpoint`, `port`, `database_name`, `engine_version` and `master_secret_arn`. The module also exposes `security_group_id`. The endpoint is a private writer hostname without a port.

[RDS manages the administrator password in Secrets Manager](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html). Terraform exposes only the secret ARN. From an authorized client with network access through the allowed security group, retrieve the administrator credentials privately and connect over TLS using the RDS CA bundle. Create a separate application login with a unique password and grant it access to the application database and ownership of its migration schema. Keep administrator credentials out of Django, Git and Terraform variables.

Use the writer hostname for `config.DB_HOST`, the port as a string for `config.DB_PORT`, the database name for `config.POSTGRES_DB` and the application login for `config.POSTGRES_USER`. Supply the application password through `django-credentials` below. For an existing installation, coordinate the Secret update and GitOps change after migrating the data. A new database starts empty.

### Seed the GitOps repository once

Clone the GitOps repository into a sibling directory and copy this branch's [Django chart](charts/django-app) into it. If the chart already exists, merge the changes and preserve its environment values.

```powershell
$gitops = Read-Host "GitOps repository URL from terraform.tfvars"
git clone --branch main $gitops ../django-gitops
New-Item -ItemType Directory -Force ../django-gitops/charts
Copy-Item -Recurse ./charts/django-app ../django-gitops/charts/
```

Edit **the GitOps copy** of `values.yaml`. Supply `config.DB_HOST`, `DB_PORT`, `POSTGRES_DB`, `POSTGRES_USER` and a comma-separated `ALLOWED_HOSTS` without spaces, schemes or ports. Use the Terraform outputs and the application role described above. The Compose hostname does not transfer automatically. Keep `DEBUG` at `"0"`. Use a stable DNS name or add the load balancer hostname in Git once allocated. The chart rolls out changes to the ConfigMap.

Leave the two-space `tag:` entry under `image:` for Jenkins. A blank initial tag prevents deployment until the first successful build. Argo CD supplies `image.repository`. Keep passwords, tokens and Django keys out of both repositories.

```powershell
git -C ../django-gitops add charts/django-app
git -C ../django-gitops diff --cached
git -C ../django-gitops commit -m "Seed Django deployment chart"
git -C ../django-gitops push origin main
```

## Credentials and first deployment

Use a secret manager or protected files **outside both repositories**. For the examples below, each file contains one unquoted `KEY=value` per line. Supply values locally. Never include these files in a Docker build context.

| File | Keys |
| --- | --- |
| `admin.env` | `jenkins-admin-user`, `jenkins-admin-password` |
| `writer.env` | `username`, `token` for the GitOps bot |
| `grafana.env` | `admin-user` and `admin-password` for the Grafana administrator |
| `django.env` | Stable `SECRET_KEY` and the database's `POSTGRES_PASSWORD` |
| `reader.env` (private GitOps only) | `type=git`, `url` matching GitOps exactly, `username`, read-only `password` token |

Create missing namespaces and Secrets once. Keep the existing Django key if continuing from lesson 7.

```powershell
$secure = Read-Host "Absolute path to protected files"
kubectl -n jenkins create secret generic jenkins-admin "--from-env-file=$secure/admin.env"
kubectl -n jenkins create secret generic gitops-writer "--from-env-file=$secure/writer.env"
kubectl create namespace monitoring
kubectl -n monitoring create secret generic grafana-admin "--from-env-file=$secure/grafana.env"
kubectl create namespace django
kubectl -n django create secret generic django-credentials "--from-env-file=$secure/django.env"
```

For private GitOps only, prepare the repository Secret before installing Argo CD.

```powershell
kubectl create namespace argocd
kubectl -n argocd create secret generic django-reader "--from-env-file=$secure/reader.env"
kubectl -n argocd label secret django-reader argocd.argoproj.io/secret-type=repository
```

Now run a full plan and inspect it. The apply installs Jenkins, Argo CD and the monitoring stack. It can trigger a real ECR push, a GitOps commit, migrations and a public load balancer. Subsequent infrastructure updates use full plans.

```powershell
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

## Verify and operate

Confirm the current context points to the intended EKS cluster. Check that the pods are ready, the monitoring PVC is bound and both the Prometheus and Grafana Services exist.

```powershell
kubectl config current-context
kubectl get all -n jenkins
kubectl get all -n argocd
kubectl get all -n monitoring
kubectl get prometheus,servicemonitors,pvc -n monitoring
```

Run each port forward in a **separate terminal** with the same AWS profile and kubeconfig. Leave the processes running during verification. Stop each with Ctrl+C.

```powershell
kubectl port-forward svc/jenkins 8080:8080 -n jenkins
kubectl port-forward svc/argocd-server 8081:443 -n argocd
kubectl port-forward svc/grafana 3000:80 -n monitoring
```

| Service | Local URL | Credentials |
| --- | --- | --- |
| Jenkins | [localhost:8080](http://localhost:8080) | Administrator from `admin.env` |
| Argo CD | [localhost:8081](https://localhost:8081) | `admin`. Run `argocd admin initial-password -n argocd` privately and rotate the initial password. |
| Grafana | [localhost:3000](http://localhost:3000) | Administrator from `grafana.env` |

### Check Grafana metrics

The [Helm settings](modules/monitoring/values.yaml) provision Prometheus as Grafana's default data source and load Kubernetes dashboards. Prometheus stores metrics on a 10 GiB EBS volume with retention limits of seven days and 8 GB. Grafana dashboards supplied by the chart reload automatically. Export manual dashboard changes before replacing the Grafana pod.

1. Allow a few scrape intervals. In Grafana, open **Explore**, choose **Prometheus** and run `count by (job) (up == 1)`. Expect nonzero counts for healthy targets. Run `up == 0` to investigate failed targets.
2. Open **Dashboards → Kubernetes / Compute Resources / Namespace (Pods)**. Select `django` and the last 15 minutes. Check CPU usage and memory for the running application pods. Use `monitoring` to check the stack itself before deploying Django.
3. Run `sum by (pod) (kube_pod_status_ready{namespace="django",condition="true"})` in Explore. Compare the results with `kubectl get pods -n django`. A ready application pod should report 1. These metrics describe Kubernetes resources and pod readiness. They do not measure Django HTTP latency.
4. If panels are empty, check the selected time range and namespace, then run `kubectl get events -n monitoring --sort-by=.lastTimestamp`. For a pending volume inspect the EBS CSI driver and `ebs-sc` storage class. For Grafana startup errors check that `grafana-admin` exists with both required keys.

### Check application delivery

1. Check the Jenkins `django-docker` build and compare its source SHA to the ECR tag and the GitOps commit on `main`.
2. Verify that Argo CD reports `Synced` and `Healthy`. A missing initial image tag can cause a comparison error until the first GitOps push.
3. Check the migration logs on failure, verify the external hostname returns `Django is running.` at `/`, and confirm the HPA shows CPU values. Configure TLS before sending credentials over the network.

```powershell
aws ecr list-images --region eu-central-1 --repository-name lesson-5-ecr
kubectl -n argocd get applications
kubectl -n django get jobs,pods,svc,hpa
kubectl -n django rollout status deployment/django-app
kubectl -n django exec deployment/django-app -- python manage.py migrate --check
kubectl -n django top pods
```

Watch capacity during builds. The HPA does not add worker nodes. If you rotate external Secrets, restart affected workloads. To roll back the app, revert the GitOps tag to a known ECR image after checking database compatibility.

## Cleanup and Git safety

Check `kubectl get pvc -n monitoring` before retiring monitoring. The EBS storage class deletes its backing volume when the claim is deleted. Preserve needed metrics first. Review any retained volumes and Prometheus Operator CRDs after uninstalling the release.

Stop the Jenkins job before teardown. For full application removal, delete the Argo CD Application with cascading cleanup while the controller is still running, then wait for the public load balancer to disappear. Protect database data and back up the Jenkins volume. Removing the Jenkins namespace deletes its Secrets and can delete its EBS volume. Review a targeted plan for the CI modules before removing them. Preserve the shared EKS, VPC, ECR and state backend unless explicitly retiring them. A full destroy against the active backend is unsafe. Retained infrastructure continues to incur charges.

Keep `.terraform.lock.hcl` under version control. Review `git status --short` and `git diff --cached` before committing. Ignore rules cannot protect credentials embedded in tracked files. Rotate any exposed credentials immediately.

## Database module

The [RDS module](modules/rds) uses the VPC's private subnets. Its security group accepts only the database port from the configured client security group. The root configuration uses the EKS cluster security group shared by managed nodes, so this rule covers more than just Django pods. For finer isolation, pass a dedicated application security group in a separate deployment.

| `engine` | `use_aurora` | AWS engine | Default parameter family | Port |
| --- | --- | --- | --- | --- |
| `postgres` | `false` | `postgres` | `postgres16` | 5432 |
| `postgres` | `true` | `aurora-postgresql` | `aurora-postgresql16` | 5432 |
| `mysql` | `false` | `mysql` | `mysql8.4` | 3306 |
| `mysql` | `true` | `aurora-mysql` | `aurora-mysql8.0` | 3306 |

Standard RDS creates one `aws_db_instance`. With Multi-AZ enabled, AWS manages a standby. Aurora creates a cluster and its initial writer. Multi-AZ adds a reader in another zone for failover. Disabling it leaves one Aurora compute instance. Use the cluster writer endpoint even after failover.

**Cost and compatibility** — The default is Multi-AZ PostgreSQL on `db.r6g.large`. Review pricing before applying. The lesson 4 Django image uses PostgreSQL. MySQL works as a database module option, but using it with Django also requires changing the application driver, settings and migration strategy.

### Example for another Terraform root

This repository already calls the module in [main.tf](main.tf). The following example assumes the same VPC and EKS outputs. To provision a second database, give the module block and its `identifier` different names.

```hcl
module "rds" {
  source                   = "./modules/rds"
  identifier               = "orders-db"
  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  client_security_group_id = module.eks.cluster_security_group_id

  use_aurora     = true
  engine         = "postgres"
  engine_version = null
  instance_class = "db.r6g.large"
  multi_az       = true
  database_name  = "orders"

  parameters = {
    max_connections = 150
    log_statement   = "none"
    work_mem        = 4096
  }
}
```

### Input reference

Edit [terraform.tfvars.example](terraform.tfvars.example) only as a reference. Put real settings in the ignored `terraform.tfvars`. The first five inputs below are top-level root variables. The remaining optional settings are grouped under `database` in the root. When calling the module directly, pass each input by its own name.

| Module input | Default | Meaning |
| --- | --- | --- |
| `use_aurora` | `false` | Choose standard RDS or Aurora. |
| `engine` | `postgres` | Select `postgres` or `mysql`. The module adds the appropriate Aurora engine name. |
| `engine_version` | `null` | Select the latest available release in the default family. Set an exact AWS version string for a controlled rollout. The module looks up its parameter family. |
| `instance_class` | `db.r6g.large` | Provisioned class for the RDS instance or every Aurora member. Check regional availability for the selected version. |
| `multi_az` | `true` | Enable an RDS standby or an Aurora reader in a second zone. |
| `identifier` | Required, root uses `lesson-db` | Unique resource prefix, 2–48 lowercase letters, digits or single internal hyphens, beginning with a letter. |
| `vpc_id` | Required, wired by root | VPC for the database security group. |
| `subnet_ids` | Required, wired by root | Private subnets in that VPC spanning at least two availability zones. Keep their order stable for Aurora placement. |
| `client_security_group_id` | Required, wired by root | Source security group allowed to connect. |
| `database_name` | `django` | Initial database name. Use 1–63 alphanumeric characters starting with a letter. Avoid reserved names. |
| `master_username` | `dbadmin` | Administrator login. Use 1–16 letters, digits or underscores starting with a letter. Avoid reserved names. |
| `allocated_storage` | `50` | Standard RDS gp3 storage in GiB, 20–65536. Aurora manages storage automatically. |
| `parameters` | `{}` | Optional tuning object. Omitted fields use the defaults below. |
| `parameters.max_connections` | `150` | Positive integer connection limit for either engine. Size for available memory and connection pools. |
| `parameters.log_statement` | `none` | PostgreSQL only. Options are `none`, `ddl`, `mod`, `all`. Statement logs may expose sensitive values. |
| `parameters.work_mem` | `4096` | PostgreSQL only. Per-operation memory in KiB, minimum 64. One query can use multiple allocations. |
| `backup_retention_period` | `7` | Automated backup retention in days, 1–35. |
| `deletion_protection` | `true` | Block deletion in AWS until explicitly disabled and applied. |

PostgreSQL uses `rds.force_ssl`. MySQL uses `require_secure_transport` and omits the PostgreSQL-only settings. Aurora MySQL sets the connection limit on each instance and the transport policy on the cluster. Parameter changes use `pending-reboot`. Check pending changes and schedule a reboot when needed. Storage is encrypted and instances have no public access.

### Changing the database

For a new deployment, change only `use_aurora` to switch topology. For example, these root settings select a single Aurora MySQL writer.

```hcl
use_aurora     = true
engine         = "mysql"
engine_version = null
instance_class = "db.r6g.large"
multi_az       = false
```

Use `aws rds describe-db-engine-versions --region eu-central-1 --engine aurora-mysql --query "DBEngineVersions[].EngineVersion"` to find valid versions. Substitute the AWS engine from the table. Use `aws rds describe-orderable-db-instance-options` to confirm class compatibility. A null version can pick up new minor releases on subsequent plans. Review changes before applying and pin a tested version for production.

**Switching an existing database can replace resources and does not migrate data.** Create a second module with a unique identifier, migrate and verify data, change the client endpoint and credentials, then retire the previous database separately. For intentional deletion, first apply `deletion_protection = false` on the existing database. Final snapshots use `<identifier>-rds-final` or `<identifier>-aurora-final`. Ensure the name is available before deleting. Never disable protection just to get past an unexpected replacement.

### Local module checks

From the repository root, initialize the standalone module and run its mocked plans. These checks require the AWS provider but no AWS account or live backend.

```powershell
terraform -chdir=modules/rds init -backend=false
terraform -chdir=modules/rds validate
terraform -chdir=modules/rds test
```
