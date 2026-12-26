# Lessons 8-9 - Django delivery with Jenkins and Argo CD

Run commands from this branch's repository root in PowerShell. See [TASK.md](TASK.md) for the assignment. Provisioning, the first build and subsequent updates require real infrastructure and can incur AWS charges.

## How a change reaches EKS

```mermaid
flowchart TD
    Source["Django code repository · lesson-4"] -->|Jenkins polls for commits| Jenkins["Jenkins · Kaniko and Git agent"]
    Jenkins -->|1. Push image tagged with commit SHA| ECR["Amazon ECR"]
    Jenkins -->|2. Update image.tag in values.yaml| GitOps["GitOps repository · main"]
    GitOps -->|Argo CD tracks the Helm chart| Argo["Argo CD"]
    Argo -->|Sync config, run migrations, roll out Django| EKS["Amazon EKS · django namespace"]
    ECR -->|EKS pulls the tagged image| EKS
```

1. Terraform installs Jenkins and its Job DSL configuration from [modules/jenkins](modules/jenkins). The job embeds the [Jenkinsfile](Jenkinsfile) from this branch. Run Terraform again after editing the pipeline.
2. Jenkins queues the initial build and polls the Django source branch every five minutes. It checks out the trusted `lesson-4` source. Kaniko builds `web/Dockerfile` using `web/` as context on an ephemeral Kubernetes agent. Its service account assumes an IAM role for the project's ECR repository.
3. After the push, the Git container changes only `image.tag` in the separate GitOps repository's `charts/django-app/values.yaml`. The tag is the source commit SHA. An unchanged tag skips the commit. The job pushes to `main` without force. If another push wins the race, rerun the build.
4. Terraform installs Argo CD and the [Application chart](modules/argo_cd/charts). Argo CD tracks the same GitOps path on `main`, supplies the ECR repository from Terraform and automatically syncs Django in the `django` namespace with pruning and self-healing. Terraform does not install a second Django release.
5. The Django ConfigMap syncs first. A [migration Job](charts/django-app/templates/migrate.yaml) runs before the Deployment. A failed migration blocks rollout. Use backward-compatible migrations. The Service forwards port 80 to Gunicorn on 8000. Metrics Server supplies CPU metrics for 2-6 pods at a 70% target.

## One-time preparation

Install Terraform 1.14, AWS CLI v2, kubectl, Git and Helm 3. Use a temporary AWS profile with permission to manage the backend, network, ECR, EKS, EBS and IAM roles, including passing roles. Sign in through your organization's AWS access portal and choose the correct account and role. Configure the profile once with `aws configure sso --profile lessons`. Supply the portal URL and Identity Center region from your administrator. The infrastructure runs in Frankfurt.

```powershell
$env:AWS_PROFILE = "lessons"
aws sso login --profile lessons
aws sts get-caller-identity
Copy-Item terraform.tfvars.example terraform.tfvars
```

Check the account and role before proceeding. Edit the ignored `terraform.tfvars` once. Use HTTPS GitHub URLs ending in `.git`, without credentials.

- `state_bucket` must match the lesson 5/7 bucket exactly for an existing environment.
- `github_repo_url` points to the source repository containing `web/Dockerfile` on `github_branch`. The default checkout assumes public read access. Only build trusted branches because the Dockerfile runs with ECR push access.
- `gitops_repo_url` points to a **different repository** with an initialized `main` branch. Grant a dedicated Jenkins identity Contents read/write on that repository only. Its branch rules must permit the bot's direct pushes. For a private repository set `private_gitops = true` and supply Argo CD with separate read-only credentials below.

### Seed the GitOps repository once

Clone the GitOps repository into a sibling directory and copy this branch's [Django chart](charts/django-app) into it. If the chart already exists, merge the changes and preserve its environment values.

```powershell
$gitops = Read-Host "GitOps repository URL from terraform.tfvars"
git clone --branch main $gitops ../django-gitops
New-Item -ItemType Directory -Force ../django-gitops/charts
Copy-Item -Recurse ./charts/django-app ../django-gitops/charts/
```

Edit **the GitOps copy** of `values.yaml`. Supply `config.DB_HOST`, `DB_PORT`, `POSTGRES_DB`, `POSTGRES_USER` and a comma-separated `ALLOWED_HOSTS` without spaces, schemes or ports. Provide a reachable PostgreSQL server and a database user with migration permissions. The Compose hostname does not transfer automatically. No RDS instance is created. Keep `DEBUG` at `"0"`. Use a stable DNS name or add the load balancer hostname in Git once allocated. The chart rolls out changes to the ConfigMap.

Leave the two-space `tag:` entry under `image:` for Jenkins. A blank initial tag prevents deployment until the first successful build. Argo CD supplies `image.repository`. Keep passwords, tokens and Django keys out of both repositories.

```powershell
git -C ../django-gitops add charts/django-app
git -C ../django-gitops diff --cached
git -C ../django-gitops commit -m "Seed Django deployment chart"
git -C ../django-gitops push origin main
```

## Terraform and cluster access

The S3 backend deliberately retains `lesson-5/terraform.tfstate` and DynamoDB locking. Use the same default workspace. Stop applying older branches against this state because their configurations omit later resources. The versioned AES256 bucket blocks public access and has `prevent_destroy`. Removing its configuration or deleting it through AWS bypasses that Terraform safeguard.

**New environments only** - Temporarily comment out the entire block in `backend.tf`. Run `terraform init`, then `terraform plan "-target=module.s3_backend" -out=tfplan`. Review the plan before `terraform apply tfplan`. Restore the block and run `terraform init -migrate-state "-backend-config=bucket=$bucket"` with `$bucket` set to the exact bucket name. Confirm the destination before copying state. Preserve local backups securely.

For an existing backend skip the bootstrap. Verify the expected VPC, ECR and cluster state before applying. Stop on unexpected replacement or missing state. If migrating an existing manual Helm deployment, back up application data and coordinate removal of the old Helm release before Argo CD takes ownership. Never have two controllers managing the same objects.

```powershell
$bucket = Read-Host "Exact state_bucket from terraform.tfvars"
terraform init "-backend-config=bucket=$bucket"
terraform validate
terraform state list
terraform plan "-target=module.s3_backend" "-target=module.vpc" "-target=module.ecr" "-target=module.eks" -out=tfplan
```

Review each saved plan before applying. Applying it executes immediately. The first stage prepares the cluster before the Helm and Kubernetes providers connect. The VPC retains three public and three private subnets and a shared NAT gateway. EKS uses public subnets. Its public API has no CIDR restriction. Restrict access to trusted networks before production use. Review existing Metrics Server, OIDC and EBS CSI installations before adding Terraform-managed versions.

```powershell
terraform apply tfplan
aws eks update-kubeconfig --region eu-central-1 --name lesson-7-eks-cluster
kubectl config current-context
kubectl get nodes
terraform plan "-target=module.jenkins.kubernetes_namespace_v1.jenkins" -out=tfplan
```

After reviewing, run `terraform apply tfplan` to prepare the Jenkins namespace. Use the cluster creator role or an authorized EKS access entry. If the namespace is already managed elsewhere, reconcile ownership before applying.

## Credentials and first deployment

Use a secret manager or protected files **outside both repositories**. For the examples below, each file contains one unquoted `KEY=value` per line. Supply values locally. Never include these files in a Docker build context.

| File | Keys |
| --- | --- |
| `admin.env` | `jenkins-admin-user`, `jenkins-admin-password` |
| `writer.env` | `username`, `token` for the GitOps bot |
| `django.env` | Stable `SECRET_KEY` and the database's `POSTGRES_PASSWORD` |
| `reader.env` (private GitOps only) | `type=git`, `url` matching GitOps exactly, `username`, read-only `password` token |

Create missing namespaces and Secrets once. Keep the existing Django key if continuing from lesson 7.

```powershell
$secure = Read-Host "Absolute path to protected files"
kubectl -n jenkins create secret generic jenkins-admin "--from-env-file=$secure/admin.env"
kubectl -n jenkins create secret generic gitops-writer "--from-env-file=$secure/writer.env"
kubectl create namespace django
kubectl -n django create secret generic django-credentials "--from-env-file=$secure/django.env"
```

For private GitOps only, prepare the repository Secret before installing Argo CD.

```powershell
kubectl create namespace argocd
kubectl -n argocd create secret generic django-reader "--from-env-file=$secure/reader.env"
kubectl -n argocd label secret django-reader argocd.argoproj.io/secret-type=repository
```

Now run a full plan and inspect it. The apply installs both controllers and can trigger a real ECR push, a GitOps commit, migrations and a public load balancer. Subsequent infrastructure updates use full plans.

```powershell
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

## Verify and operate

Jenkins and Argo CD use internal Services. Open separate local terminals for `kubectl -n jenkins port-forward svc/jenkins 8080:8080` and `kubectl -n argocd port-forward svc/argocd-server 8443:443`. Visit Jenkins at `http://localhost:8080` and Argo CD at `https://localhost:8443`. Use the Jenkins credentials you supplied. Retrieve Argo CD's initial password privately with `argocd admin initial-password -n argocd` if using the Argo CD CLI, and rotate it.

1. Check the Jenkins `django-docker` build and compare its source SHA to the ECR tag and the GitOps commit on `main`.
2. Verify that Argo CD reports `Synced` and `Healthy`. A missing initial image tag can cause a comparison error until the first GitOps push.
3. Check the migration logs on failure, verify the external hostname returns `Django is running.` at `/`, and confirm the HPA shows CPU values. Configure TLS before sending credentials over the network. The lesson 4 Nginx static file server is separate.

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

Stop the Jenkins job before teardown. For full application removal, delete the Argo CD Application with cascading cleanup while the controller is still running, then wait for the public load balancer to disappear. Protect database data and back up the Jenkins volume. Removing the Jenkins namespace deletes its Secrets and can delete its EBS volume. Review a targeted plan for the CI modules before removing them. Preserve the shared EKS, VPC, ECR and state backend unless explicitly retiring them. A full destroy against the active backend is unsafe. Retained infrastructure continues to incur charges.

Keep `.terraform.lock.hcl` under version control. Review `git status --short` and `git diff --cached` before committing. Ignore rules cannot protect credentials embedded in tracked files. Rotate any exposed credentials immediately.
