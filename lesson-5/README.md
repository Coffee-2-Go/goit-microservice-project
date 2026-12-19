# Lesson 5 · AWS infrastructure with Terraform

On the `lesson-5` branch, run `cd lesson-5` from the repository root before following this guide. If you have existing local state in the old root, preserve it and migrate it before starting a new environment.

| Path                  | Purpose                                                                                                                                                                                                               |
| --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `main.tf`             | AWS provider in Frankfurt (`eu-central-1`) and module inputs                                                                                                                                                          |
| `backend.tf`          | Encrypted S3 state at `lesson-5/terraform.tfstate` with DynamoDB locking                                                                                                                                              |
| `outputs.tf`          | VPC ID, ECR URL, bucket name and URL, and lock table name                                                                                                                                                             |
| `modules/s3-backend/` | Versioned S3 bucket with AES256 encryption and bucket-owner enforcement, plus a DynamoDB table keyed by `LockID`                                                                                                      |
| `modules/vpc/`        | VPC `10.0.0.0/16` across three zones. Three public subnets route through an internet gateway. Three private subnets share a NAT gateway in the first public subnet.                                                   |
| `modules/ecr/`        | Private repository with scan on push and expiry of untagged images pushed more than two days ago. The policy denies non-TLS requests from non-service principals. IAM permissions still control push and pull access. |

The single NAT gateway incurs charges while provisioned. An outage in its zone affects outbound internet access for all private subnets.

## Sign in from a local terminal

Install [Terraform CLI](https://developer.hashicorp.com/terraform/install) and [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html). Use a Terraform release supporting `dynamodb_table`, such as 1.14.0. The assignment requires DynamoDB locking, which [HashiCorp has deprecated](https://developer.hashicorp.com/terraform/language/backend/s3).

1. Open your organization's AWS access portal, select the intended account and permission set, and open the Management Console in Frankfurt. Use a deployment role with permissions to manage the project's S3, DynamoDB, VPC/EC2 and ECR resources, including access to the state object and lock table.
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

Review the saved plan before applying. In the Frankfurt console, match the VPC ID and subnets under VPC and the repository URL under ECR → Private repositories to the Terraform outputs.

## Clean up

**Do not run a full destroy while using this S3 backend.** Terraform manages its own state bucket and lock table. Deleting them during a run can interrupt state updates. A versioned bucket containing old versions also cannot be deleted while nonempty.

To keep the backend, review a targeted cleanup and confirm only the intended resources are listed. Preserve any needed ECR images and empty the repository before deleting it.

```powershell
terraform destroy "-target=module.vpc" "-target=module.ecr"
terraform state list
```

A later full apply will recreate those modules. For permanent teardown of a dedicated environment, stop all other Terraform runs, comment out the backend block, and run `terraform init -migrate-state` to copy state back to local storage. Verify the local `terraform.tfstate` and `terraform state list`, and keep a secure backup outside Git. Only after confirming the bucket is dedicated and its history can be discarded, empty all versions and delete markers in S3. Run `terraform destroy` locally, review the proposed deletions and confirm. Restore `backend.tf` before committing.
