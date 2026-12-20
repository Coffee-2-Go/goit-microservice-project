# Lesson 7 · Django on Amazon EKS

Run `cd lesson-7` on the `lesson-7` branch. Commands below use PowerShell. See [TASK.md](../TASK.md) and review the [Django prerequisites](#django-prerequisites) before provisioning anything.

**Continuing from lesson 5** — Use the same AWS account, region, bucket, default workspace and `lesson-5/terraform.tfstate` key. Skip bootstrap if the backend exists. Once lesson 7 manages this state, stop applying lesson 5 against it. Its configuration lacks EKS and could plan to delete the cluster.

## Project structure

The following modules are shared with lesson 5. Lesson 7 adds `modules/eks/` for the control plane, IAM roles and two initial workers in public subnets. The Helm chart under `charts/django-app/` contains the Deployment, LoadBalancer Service, CPU autoscaler and ConfigMap. It references an existing Kubernetes Secret.

The state bucket enables all four [S3 Block Public Access controls](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html). [prevent_destroy](https://developer.hashicorp.com/terraform/language/meta-arguments/lifecycle) rejects plans to delete or replace the bucket while its resource block remains in the configuration. It cannot stop direct AWS deletions or protect the bucket if the entire resource block is removed.

| Path                  | Purpose                                                                                                                                                                                                               |
| --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `main.tf`             | AWS provider in Frankfurt (`eu-central-1`) and module inputs                                                                                                                                                          |
| `backend.tf`          | Encrypted S3 state at `lesson-5/terraform.tfstate` with DynamoDB locking                                                                                                                                              |
| `outputs.tf`          | VPC ID, ECR URL, bucket name and URL, and lock table name                                                                                                                                                             |
| `modules/s3-backend/` | Versioned S3 bucket with AES256 encryption and bucket-owner enforcement, plus a DynamoDB table keyed by `LockID`                                                                                                      |
| `modules/vpc/`        | VPC `10.0.0.0/16` across three zones. Three public subnets route through an internet gateway. Three private subnets share a NAT gateway in the first public subnet.                                                   |
| `modules/ecr/`        | Private repository with scan on push and expiry of untagged images pushed more than two days ago. The policy denies non-TLS requests from non-service principals. IAM permissions still control push and pull access. |

The single NAT gateway incurs charges while provisioned. An outage in its zone affects outbound internet access for all private subnets.

## Before provisioning

Restrict the [public EKS API endpoint](https://docs.aws.amazon.com/eks/latest/userguide/config-cluster-endpoint.html) to trusted admin CIDRs or use private access with a working network path. The current public endpoint has no CIDR restriction. The standalone security group is not attached. Use the cluster creator role or an authorized EKS access entry. If Metrics Server already exists, reconcile it with Terraform before applying to avoid duplicate installations.

## Sign in from a local terminal

Install [Terraform CLI](https://developer.hashicorp.com/terraform/install) and [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html). Use a Terraform release supporting `dynamodb_table`, such as 1.14.0. The assignment requires DynamoDB locking, which [HashiCorp has deprecated](https://developer.hashicorp.com/terraform/language/backend/s3).

1. Open your organization's AWS access portal, select the intended account and permission set, and open the Management Console in Frankfurt. Use a deployment role with permissions to manage the project's S3, DynamoDB, VPC/EC2, ECR, EKS and IAM resources, including permission to pass the EKS roles and access to the state object and lock table.
2. A console login alone does not authenticate local Terraform. For [IAM Identity Center](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html), run `aws configure sso --profile lesson-5` once. Enter the SSO session name, portal start URL and Identity Center region supplied by your administrator. That region can differ from Frankfurt. Authorize in the browser, choose the same account and role, and set the default CLI region to `eu-central-1`.
3. In a clean PowerShell session without static AWS credential variables, run the following. For Bash, replace the first line with `export AWS_PROFILE=lesson-5`.

```powershell
$env:AWS_PROFILE = "lesson-5"
aws sso login --profile lesson-5
aws sts get-caller-identity
```

Check the account and role against the console before continuing. Stop if they differ. Repeat the login when the session expires. If your organization provides a different temporary credential profile, select that profile and verify the identity before using Terraform.

## Select the state bucket in each session

For a new environment, choose a globally unique S3 bucket name. For an existing environment, enter the team's exact bucket name. Keep this value unchanged throughout the session. Terraform uses it both to manage the bucket and to initialize the backend.

```powershell
$env:TF_VAR_state_bucket = Read-Host "State bucket name"
```

In Bash, use `export TF_VAR_state_bucket=your-bucket-name` and replace `$env:TF_VAR_state_bucket` with `$TF_VAR_state_bucket` below.

## First deployment only

Choose one person to bootstrap a **new** environment from a clean checkout. If the team already has a backend, skip to the next section. Never create a second local state for existing resources.

1. Check that `terraform-locks` is available in the target account and region. If renamed, change it in both `main.tf` and `backend.tf`.
2. Temporarily comment out the entire Terraform block in `backend.tf`. This lets Terraform create its own backend using local state. Run the following in PowerShell.

```powershell
terraform init
terraform validate
terraform plan "-target=module.s3_backend" -out=tfplan
terraform apply tfplan
```

Review the plan before applying. Applying a saved plan executes it without another approval prompt. Use targeting only for this bootstrap. If creation fails, preserve the local state and resolve the error before migrating.

3. Restore the S3 block with the agreed names. Run the migration and confirm copying local state only after checking the destination. Stop if the destination already contains unexpected state.

```powershell
terraform init -migrate-state "-backend-config=bucket=$env:TF_VAR_state_bucket"
terraform state list
```

Check that the backend resources appear and that the S3 console shows the state object under `lesson-5/` with versioning enabled. Protect any local backups. Continue with a full plan.

## Deploy or update

For an existing environment, use the team's backend settings with the S3 block enabled. Confirm the expected resources appear in the state list. Investigate missing state or unexpected replacements before applying.

```powershell
terraform init "-backend-config=bucket=$env:TF_VAR_state_bucket"
terraform validate
terraform state list
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

Review the saved plan before applying. Stop if existing shared resources would be replaced. Verify all four public access controls in the S3 Permissions tab after applying. In the Frankfurt console, match the VPC ID and subnets under VPC and the repository URL under ECR → Private repositories to the Terraform outputs.

## Build the lesson 4 image and connect to EKS

Install Docker with Linux containers, kubectl and Helm. Create a clean worktree once. The Dockerfile copies the entire web directory, so keep local credentials outside it. The image tag identifies the checked-out commit.

```powershell
git fetch origin lesson-4
git worktree add --detach ../../lesson-4-app FETCH_HEAD
$tag = git -C ../../lesson-4-app rev-parse --short HEAD
$repo = terraform output -raw ecr_repository_url
$registry = $repo.Split('/')[0]
aws ecr get-login-password --region eu-central-1 | docker login --username AWS --password-stdin $registry
docker build --platform linux/amd64 -t "${repo}:$tag" ../../lesson-4-app/web
docker push "${repo}:$tag"
docker logout $registry

aws eks update-kubeconfig --region eu-central-1 --name lesson-7-eks-cluster
kubectl config current-context
kubectl get nodes
kubectl top nodes
```

Terraform manages the [Metrics Server EKS add-on](https://docs.aws.amazon.com/eks/latest/userguide/metrics-server.html). Allow time for metrics to appear. The HPA targets 70% CPU utilization across 2–6 pods. At 250m CPU and 512Mi memory per pod, six replicas request 1.5 CPUs and 3 GiB in total. Check actual node capacity and tune requests under load. The HPA does not add nodes.

## Django prerequisites

Use a PostgreSQL database reachable from the EKS pods. This chart does not create one. Allow database traffic from the cluster and grant the Django user permission to run migrations in its database. The lesson 4 Compose hostname only works if it also resolves inside EKS.

Check the kubectl context first. Create the namespace once and create a Secret with the two keys below using your secret manager. Alternatively, prepare a protected UTF-8 file **outside the repository** with one unquoted `KEY=value` line each for `SECRET_KEY` and `POSTGRES_PASSWORD`. Generate a strong Django key once and share it across replicas. Use the actual database password.

```powershell
kubectl config current-context
kubectl create namespace django
$secretFile = Read-Host "Absolute path to the protected credentials file"
kubectl -n django create secret generic django-credentials "--from-env-file=$secretFile"
```

Restrict access to the file and the Secret. Keep credentials out of Helm values and CLI arguments. Use a different Secret name from the old chart-managed Secret. If upgrading, migrate the existing credentials first, rotate any exposed values and review previous Helm release history. Restart the Deployment after rotating the external Secret.

Create `.local/values.yaml` under `lesson-7/` with the following non-secret values. Replace the sample host, user and database. Set `ALLOWED_HOSTS` to your public DNS name if known, without a scheme, port or path. Otherwise leave the local hosts until the load balancer has a hostname.

```yaml
existingSecret: django-credentials
config:
  DB_HOST: "db.example.internal"
  DB_PORT: "5432"
  POSTGRES_DB: "django"
  POSTGRES_USER: "django"
  DEBUG: "0"
  ALLOWED_HOSTS: "localhost,127.0.0.1"
```

## Helm deployment and verification

Use the repository and commit tag from the build step. The chart requires both and a database host. Use the same release name for upgrades. The chart now names resources after the release, so check for resource replacements if an older release had a name other than `django-app`.

```powershell
$chart = "./charts/django-app"
$settings = @("-f", ".local/values.yaml", "--set-string", "image.repository=$repo", "--set-string", "image.tag=$tag")
helm lint $chart --strict @settings
helm template django-app $chart -n django @settings
helm upgrade --install django-app $chart -n django --reset-values @settings
kubectl -n django rollout status deployment/django-app
kubectl -n django exec deployment/django-app -- python manage.py migrate --noinput
kubectl -n django exec deployment/django-app -- python manage.py migrate --check
kubectl -n django get svc django-app-service
```

Run migrations once per release before directing users to the app. If the external address is pending, repeat the Service check. Add the load balancer hostname or your DNS alias to `config.ALLOWED_HOSTS` in the same values file, separated by commas without spaces. Keep the list specific. Reapply the settings to roll out the updated ConfigMap.

```powershell
helm upgrade django-app $chart -n django --reset-values @settings
kubectl -n django rollout status deployment/django-app
kubectl -n django get pods,svc,hpa
kubectl -n django top pods
kubectl -n django logs deployment/django-app
```

Verify that the allowed hostname returns `Django is running.` at `/` over HTTP port 80. The Service forwards to Gunicorn on port 8000. The sample home page does not query PostgreSQL. Verify the migration check separately and confirm that the HPA shows CPU values under load. Configure TLS before sending credentials over the network. The lesson 4 Nginx static file server is separate from this chart.

## Clean up lesson 7

Check the current context. Uninstall the release and wait for the AWS load balancer to disappear before deleting the cluster.

```powershell
helm uninstall django-app -n django --wait
kubectl -n django get svc
terraform plan -destroy "-target=module.eks" -out=tfplan
```

Inspect the plan. Proceed with `terraform apply tfplan` only if it removes the intended EKS resources and preserves the shared VPC, ECR, S3 and DynamoDB resources. Verify with `terraform state list`. Targeted cleanup is exceptional. A later full apply will recreate EKS. Shared resources such as NAT continue to incur charges. Avoid a full destroy against the active backend.

## Keep state and credentials out of Git

Use local AWS profiles and store local artifacts under `.local/`. Keep the provider lock file tracked. Inspect `git status --short` and `git diff --cached` before committing. Ignore rules cannot protect secrets in tracked files. Rotate any exposed credentials immediately.
