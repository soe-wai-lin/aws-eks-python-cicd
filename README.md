# Python API on AWS EKS - GitHub Actions CI/CD

This repository deploys a Python API from Docker to Amazon ECR and Amazon EKS.
Infrastructure and application delivery are separate workflows, with isolated `dev`
and `prod` GitHub Environments and Terraform state.

## Repository structure

```text
.github/workflows/
├── dev-app-deploy.yml
├── dev-infrastructure.yml
├── dev-destroy.yml
├── prod-app-deploy.yml
├── prod-infrastructure.yml
└── prod-destroy.yml
terraform/
├── bootstrap/                 # OIDC provider, bootstrap IAM role, state bucket
├── modules/
│   ├── network/
│   ├── eks/
│   └── ecr/
└── environments/
    ├── dev/
    └── prod/
```

## Prerequisites

- AWS CLI v2, Terraform 1.10 or later, kubectl, Docker and Git.
- Permission to create IAM, OIDC, S3, VPC, EKS and ECR resources.
- A GitHub repository and administrator access to its Actions settings.
- A supported EKS Kubernetes version in the selected region.
- Separate AWS accounts or clearly isolated resource prefixes for dev and prod.

The example region is `ap-southeast-1`. The Terraform configurations currently
use `t3.small` worker nodes for dev and `t3.medium` worker nodes for prod.

# Step-by-step AWS and GitHub setup

The steps below describe the full setup. Replace example account IDs, repository
names and bucket names with values for your deployment.

## 1. Choose state and naming values

Use separate Terraform state keys:

```text
aws-eks-python-cicd/dev/terraform.tfstate
aws-eks-python-cicd/prod/terraform.tfstate
```

Use separate, globally unique S3 buckets when strict isolation is required.
Using separate AWS accounts is strongest. If accounts are shared, use separate
buckets, state keys, ECR repositories and cluster names.

For this repository, the environment-specific Terraform names are:

```text
dev:  python-api-dev
prod: python-api-prod
```

## 2. Create the GitHub OIDC provider and Terraform state bucket

The bootstrap Terraform creates:

- the GitHub Actions OIDC provider;
- a starter GitHub Actions IAM role;
- an S3 state bucket;
- versioning, encryption and public-access blocking for the bucket.

The starter role trusts only:

```text
repo:OWNER/REPOSITORY:ref:refs/heads/main
```

Run bootstrap from a trusted workstation with local AWS credentials:

```bash
aws configure
# or authenticate with your AWS SSO profile

cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars
```

Set values in `terraform/bootstrap/terraform.tfvars`:

```hcl
github_repository = "OWNER/REPOSITORY"
tf_state_bucket   = "globally-unique-terraform-state-bucket"
aws_region        = "ap-southeast-1"
```

Initialize and apply:

```bash
terraform init
terraform fmt
terraform validate
terraform plan
terraform apply
terraform output
```

Record:

- `github_actions_role_arn`
- `tf_state_bucket`

The bootstrap role currently attaches `AdministratorAccess`. This is a learning
starter only. Before using production, replace it with least-privilege policies
described below.

If the GitHub OIDC provider already exists in the AWS account, import or reuse
it instead of creating a duplicate.

## 3. Create plan and apply IAM roles

The workflows expect separate variables:

```text
AWS_ROLE_ARN_PLAN
AWS_ROLE_ARN_APPLY
```

Use at least two roles per environment:

- **Plan role:** read-only infrastructure access plus backend state read access.
- **Apply role:** permissions required to create/update/delete infrastructure,
  push to ECR and deploy to EKS.

For strict separation, create:

```text
dev-plan
dev-apply
prod-plan
prod-apply
```

Configure each role's trust policy for the matching GitHub Environment subject:

```text
repo:OWNER/REPOSITORY:environment:dev
repo:OWNER/REPOSITORY:environment:prod
```

The trust policy must also allow `sts.amazonaws.com` as the audience and
`sts:AssumeRoleWithWebIdentity` as the action. Limit the `sub` condition to the
environment subject, or to a narrower branch/ref rule if required.

### Minimum policy direction

Do not copy AdministratorAccess into production. Scope permissions to the
account, region, state bucket and resources used by this repository.

Plan role requirements include:

- S3 `GetObject`, `PutObject` and `DeleteObject` for the Terraform lock object
  as required by the backend;
- S3 `ListBucket` and state reads;
- AWS read APIs for VPC, IAM, EKS, ECR and related resources;
- STS access used by the AWS credentials action.

Apply role requirements include plan permissions plus create/update/delete
permissions for:

- S3 backend resources;
- VPC, subnets, route tables, Internet Gateway, NAT Gateway and endpoints;
- IAM roles and policies used by EKS;
- EKS cluster and managed node group;
- ECR repository and lifecycle policy;
- CloudWatch Logs/resources required by the EKS module;
- ECR push permissions for application deployment;
- EKS describe/update permissions and Kubernetes API access.

The plan role and apply role must also be trusted by GitHub Actions through
OIDC. No AWS access keys or secrets should be stored in GitHub.

After creating plan/apply roles, update the environment-level GitHub variables
with their ARNs.

## 4. Configure the GitHub `dev` Environment

In GitHub:

1. Open **Settings -> Environments**.
2. Select or create `dev`.
3. Optionally require reviewers and restrict deployment branches to `main`.
4. Open **Environment variables** and add:

| Variable | Example value |
|---|---|
| `AWS_REGION` | `ap-southeast-1` |
| `AWS_ROLE_ARN_PLAN` | `arn:aws:iam::<DEV_ACCOUNT>:role/dev-plan` |
| `AWS_ROLE_ARN_APPLY` | `arn:aws:iam::<DEV_ACCOUNT>:role/dev-apply` |

5. Open **Environment secrets** and add:

| Secret | Value |
|---|---|
| `TF_STATE_BUCKET` | Dev Terraform state bucket name |

The environment subject for OIDC should be:

```text
repo:OWNER/REPOSITORY:environment:dev
```

Use the dev Terraform backend state key:

```text
aws-eks-python-cicd/dev/terraform.tfstate
```

Dev configuration is in
[`terraform/environments/dev/terraform.tfvars`](terraform/environments/dev/terraform.tfvars).

## 5. Configure the GitHub `prod` Environment

In GitHub:

1. Open **Settings -> Environments**.
2. Select or create `prod`.
3. Add required reviewers and restrict deployments to protected `main`/release
   refs. Production should not deploy without explicit approval.
4. Open **Environment variables** and add:

| Variable | Example value |
|---|---|
| `AWS_REGION` | `ap-southeast-1` |
| `AWS_ROLE_ARN_PLAN` | `arn:aws:iam::<PROD_ACCOUNT>:role/prod-plan` |
| `AWS_ROLE_ARN_APPLY` | `arn:aws:iam::<PROD_ACCOUNT>:role/prod-apply` |

5. Open **Environment secrets** and add:

| Secret | Value |
|---|---|
| `TF_STATE_BUCKET` | Prod Terraform state bucket name |

The environment subject for OIDC should be:

```text
repo:OWNER/REPOSITORY:environment:prod
```

Use the prod Terraform backend state key:

```text
aws-eks-python-cicd/prod/terraform.tfstate
```

Prod configuration is in
[`terraform/environments/prod/terraform.tfvars`](terraform/environments/prod/terraform.tfvars).
It uses `t3.medium` worker nodes and `python-api-prod` resource naming.

## 6. Protect branches and environment deployments

Recommended GitHub settings:

- Require pull request reviews before merging to `main`.
- Require workflow/status checks for Terraform and application validation.
- Prevent direct production pushes or require a protected release branch.
- Require reviewers for `prod` infrastructure apply and application deploy.
- Enable the environment wait timer if a review delay is required.
- Consider separate workflow approval for destroy.

The workflows use environment-scoped variables and secrets. Repository-level
variables are not required for the current environment-scoped design.

# Infrastructure and application workflows

## Dev workflows

- `dev-infrastructure.yml`
  - runs format, init, validate and plan;
  - uses the dev plan role;
  - applies a reviewed plan to the dev environment;
  - uses `terraform/environments/dev`.
- `dev-app-deploy.yml`
  - runs pytest and builds the Docker image;
  - reads ECR/EKS outputs from dev Terraform state;
  - pushes a commit-SHA-tagged image;
  - updates and waits for the Kubernetes deployment;
  - uses the dev environment.
- `dev-destroy.yml`
  - is manually dispatched;
  - requires typing `DESTROY-DEV`;
  - destroys `terraform/environments/dev`.

## Prod workflows

- `prod-infrastructure.yml`
  - runs format, init, validate and plan;
  - uses the prod plan role;
  - applies through the protected prod environment;
  - uses `terraform/environments/prod`.
- `prod-app-deploy.yml`
  - runs pytest and builds the Docker image;
  - reads ECR/EKS outputs from prod Terraform state;
  - pushes a commit-SHA-tagged image;
  - updates and waits for the Kubernetes deployment;
  - uses the prod environment.
- `prod-destroy.yml`
  - is manually dispatched;
  - requires typing `DESTROY-PROD`;
  - destroys `terraform/environments/prod`.

Application workflows do not provision infrastructure. An application change
reads existing Terraform outputs, while infrastructure changes are delivered
through the infrastructure workflow.

# Deploy dev

## 1. Review dev Terraform

```bash
cd terraform/environments/dev
cat terraform.tfvars
```

Confirm the region, CIDRs, environment name and `t3.small` worker configuration.

## 2. Run dev infrastructure

Push a change under `terraform/**` or run `dev-infrastructure.yml` manually.
The workflow performs formatting, initialization, validation and planning.
On `main`, it proceeds to apply through the `dev` environment.

For a local equivalent:

```bash
terraform init \
  -backend-config="bucket=DEV_STATE_BUCKET" \
  -backend-config="key=aws-eks-python-cicd/dev/terraform.tfstate" \
  -backend-config="region=ap-southeast-1" \
  -backend-config="encrypt=true" \
  -backend-config="use_lockfile=true"

terraform fmt -recursive
terraform validate
terraform plan -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars
```

## 3. Deploy the dev application

Push a change under `app/**`, `k8s/**`, `Dockerfile` or the dev workflow.
The workflow tests the application, builds the image, pushes the commit-SHA tag,
updates kubeconfig and applies the Kubernetes manifests.

## 4. Verify dev

```bash
aws eks update-kubeconfig \
  --region ap-southeast-1 \
  --name python-api-dev

kubectl get nodes
kubectl get pods,svc -n python-api
kubectl rollout status deployment/python-api -n python-api --timeout=5m
```

# Deploy prod

## 1. Review prod Terraform

```bash
cd terraform/environments/prod
cat terraform.tfvars
```

Confirm:

- `environment = "prod"`;
- independent prod VPC CIDRs;
- `t3.medium` worker nodes;
- desired/min/max capacity;
- prod EKS admin role ARNs.

## 2. Run prod infrastructure

Push a change under `terraform/**` or run `prod-infrastructure.yml` manually.
The workflow performs plan validation and uses required prod environment
approval before apply.

For a local equivalent:

```bash
terraform init \
  -backend-config="bucket=PROD_STATE_BUCKET" \
  -backend-config="key=aws-eks-python-cicd/prod/terraform.tfstate" \
  -backend-config="region=ap-southeast-1" \
  -backend-config="encrypt=true" \
  -backend-config="use_lockfile=true"

terraform fmt -recursive
terraform validate
terraform plan -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars
```

Do not run the prod apply without reviewing the plan and obtaining the required
prod environment approval.

## 3. Deploy the prod application

Push an application change or run `prod-app-deploy.yml` manually. The workflow:

1. runs pytest;
2. builds the Docker image;
3. reads the prod ECR URL and EKS cluster name from Terraform state;
4. pushes the commit-SHA image;
5. updates kubeconfig;
6. applies Kubernetes manifests;
7. updates the deployment image;
8. waits for rollout completion.

## 4. Verify prod

```bash
aws eks update-kubeconfig \
  --region ap-southeast-1 \
  --name python-api-prod

kubectl get nodes
kubectl get pods,svc -n python-api
kubectl rollout status deployment/python-api -n python-api --timeout=5m
```

# Destroy an environment

Destroy workflows are intentionally manual:

```text
dev-destroy.yml  -> type DESTROY-DEV
prod-destroy.yml -> type DESTROY-PROD
```

Run the destroy workflow only after:

- confirming the environment and AWS account;
- backing up required state/data;
- obtaining required approvals;
- verifying the Terraform state key;
- accepting that ECR, EKS, VPC and related resources will be removed.

# Verification and local development

Test the application locally:

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r app/requirements.txt
pip install pytest
pytest -q app/tests
python app/src/main.py
```

Build and run it as a container:

```bash
docker build -t python-api:local .
docker run --rm -p 8080:8080 python-api:local
curl http://localhost:8080/healthz
```

# Security and operational recommendations

- Replace bootstrap `AdministratorAccess` with least-privilege policies.
- Use separate AWS accounts or isolated resources and state for prod.
- Require pull request reviews and protected branch rules.
- Require prod environment reviewers for apply/deploy/destroy.
- Pin third-party GitHub Actions to full commit SHAs.
- Restrict EKS public endpoint CIDRs where possible.
- Use private EKS API access where operationally feasible.
- Use multi-AZ NAT for production resilience.
- Add pod resource requests/limits, autoscaling and disruption controls.
- Add centralized logging, metrics and alerting.
- Use AWS Secrets Manager or another approved secret manager.
- Scan and sign container images before production promotion.
- Never store AWS access keys in GitHub.
- Review every Terraform plan before applying infrastructure.
