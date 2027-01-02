# Python API on AWS EKS - Dev/Production CI/CD

This repository deploys a Python API to Amazon EKS using Docker, Amazon ECR,
Terraform and GitHub Actions. Infrastructure and application deployment are
separate workflows. Dev and production have separate GitHub Environments,
Terraform state, ECR repositories, EKS clusters and OIDC roles.

## Target architecture

| Item | Dev | Production |
|---|---|---|
| Git branch | `dev` | `main` |
| GitHub Environment | `dev` | `prod` |
| Terraform directory | `terraform/environments/dev` | `terraform/environments/prod` |
| State key | `aws-eks-python-cicd/dev/terraform.tfstate` | `aws-eks-python-cicd/prod/terraform.tfstate` |
| ECR repository | `python-api-dev` | `python-api-prod` |
| EKS cluster | `python-api-dev` | `python-api-prod` |
| Worker size | `t3.small` | `t3.medium` |

The Kubernetes Service is `LoadBalancer`, using an AWS Network Load Balancer.
The repository uses standard EKS managed node groups, not EKS Auto Mode.
Ingress and IngressClass resources are not used.

## Repository structure

```text
.github/workflows/
├── dev-infrastructure.yml
├── dev-app-deploy.yml
├── dev-destroy.yml
├── prod-infrastructure.yml
├── prod-app-deploy.yml
└── prod-destroy.yml

terraform/
├── bootstrap/
├── modules/
│   ├── network/
│   ├── eks/
│   └── ecr/
└── environments/
    ├── dev/
    └── prod/

k8s/
├── namespace.yaml
├── configmap.yaml
├── deployment.yaml
├── service.yaml
├── kustomization.yaml
└── overlays/
    ├── dev/
    └── prod/
```

## Branching and promotion

1. Develop and test on a feature branch.
2. Open a pull request targeting `dev`.
3. Dev PR checks run tests and Terraform plan only.
4. Merge to `dev` to run Dev infrastructure/application deployment.
5. Open a pull request from `dev` to `main`.
6. Main PR checks run tests and Terraform plan only.
7. Merge to `main` to run Production infrastructure/application deployment.

Production never rebuilds the application. It resolves the source image from
the Dev ECR repository, verifies the source digest, and copies that exact image
content/digest to Prod ECR before deploying.

For a merge commit on `main`, the workflow queries the associated pull request
and uses the original PR head SHA to locate the Dev image. A manual
`workflow_dispatch` may instead supply an explicitly approved
`sha256:...` Dev image digest.

## Terraform

The environment configurations reuse local network, EKS and ECR modules.
Existing resource names, state buckets, state keys and VPC CIDRs are preserved.
Dev and production use separate state keys and separate environment variables.

Terraform state uses S3:

```text
aws-eks-python-cicd/dev/terraform.tfstate
aws-eks-python-cicd/prod/terraform.tfstate
```

The workflows use `use_lockfile=true`. Terraform plan artifacts are uploaded
with short retention and applied only by the matching environment apply job.

Infrastructure and destroy operations for the same environment share a
concurrency group. Application deployment has a separate concurrency group.
Active applies and destroys are not cancelled.

## Bootstrap

Run bootstrap from a trusted workstation using local AWS credentials:

```bash
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars
```

Set separate, globally unique bucket names:

```hcl
github_repository = "OWNER/REPOSITORY"
dev_tf_state_bucket  = "GLOBALLY_UNIQUE_DEV_STATE_BUCKET"
prod_tf_state_bucket = "GLOBALLY_UNIQUE_PROD_STATE_BUCKET"
aws_region        = "ap-southeast-1"
```

Use `OWNER/REPOSITORY` in `github_repository`, not a GitHub URL or `.git`
suffix. For example, the repository owner is `OWNER` and the repository name
is `REPOSITORY`. The AWS account ID belongs in the IAM trust-policy
`Principal.Federated` ARN, not in `github_repository`.

Then:

```bash
terraform init
terraform fmt
terraform validate
terraform plan
terraform apply
terraform output
```

Bootstrap creates or reuses the GitHub OIDC provider and separate Dev and Prod
Terraform state buckets. It does not create the environment-specific
plan/apply/ECR/deploy roles.
Those roles must be created manually using the exact policies in
[`docs/aws-iam/policies.md`](docs/aws-iam/policies.md).

## GitHub Actions OIDC roles

Create four roles per environment:

```text
Dev:
aws-eks-python-cicd-dev-plan
aws-eks-python-cicd-dev-apply
aws-eks-python-cicd-dev-ecr-push
aws-eks-python-cicd-dev-deploy

Prod:
aws-eks-python-cicd-prod-plan
aws-eks-python-cicd-prod-apply
aws-eks-python-cicd-prod-ecr-push
aws-eks-python-cicd-prod-deploy
```

The existing AWS roles use GitHub's numeric repository OIDC subject format.
The generic `repo:OWNER/REPOSITORY:environment:ENVIRONMENT` subject is not
the format used by the currently configured roles. Replace the placeholders
below with the actual GitHub owner, owner ID, repository name, repository ID,
AWS account ID and environment:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Federated": "arn:aws:iam::ACCOUNT_ID:oidc-provider/token.actions.githubusercontent.com"
            },
            "Action": "sts:AssumeRoleWithWebIdentity",
            "Condition": {
                "StringEquals": {
                    "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
                    "token.actions.githubusercontent.com:sub": "repo:REPOSITORY_OWNER@REPOSITORY_OWNER_ID/REPOSITORY_NAME@REPOSITORY_ID:environment:dev"
                }
            }
        }
    ]
}
```

```text
Prod subject:
repo:REPOSITORY_OWNER@REPOSITORY_OWNER_ID/REPOSITORY_NAME@REPOSITORY_ID:environment:prod
```

The repository subject includes GitHub numeric owner and repository IDs:

```text
repo:REPOSITORY_OWNER@REPOSITORY_OWNER_ID/REPOSITORY_NAME@REPOSITORY_ID:environment:ENVIRONMENT
```

The existing Dev roles were observed with environment-specific subjects:

```text
aws-eks-python-cicd-dev-plan
aws-eks-python-cicd-dev-apply
aws-eks-python-cicd-dev-ecr-push
aws-eks-python-cicd-dev-deploy
```

The existing Prod roles were observed with `environment:prod` subjects:

```text
aws-eks-python-cicd-prod-plan
aws-eks-python-cicd-prod-apply
aws-eks-python-cicd-prod-ecr-push
aws-eks-python-cicd-prod-deploy
```

The workflows never use static AWS access keys.

Role responsibilities:

- Plan: Terraform init/refresh/plan and read-only AWS access.
- Apply: Terraform state and resource create/update/delete.
- ECR push: Dev image push; Prod promotion also reads Dev and writes Prod ECR.
- EKS deploy: `eks:DescribeCluster` plus namespace-scoped Kubernetes access.

The Plan, ECR Push and EKS Deploy roles do not receive
`AmazonEKSClusterAdminPolicy`.

### Observed policy corrections required

The following AWS IAM defects were found in the existing role configuration:

1. `aws-eks-python-cicd-prod-plan` has trailing spaces in the S3 ARNs and
   references the Dev state key. It must use the Prod bucket and:

   ```text
   arn:aws:s3:::PROD_STATE_BUCKET
   arn:aws:s3:::PROD_STATE_BUCKET/aws-eks-python-cicd/prod/terraform.tfstate
   arn:aws:s3:::PROD_STATE_BUCKET/aws-eks-python-cicd/prod/terraform.tfstate.tflock
   ```

2. `aws-eks-python-cicd-prod-apply` has no attached or inline permissions.
   Attach the Prod apply policy described below.

3. `aws-eks-python-cicd-prod-ecr-push` grants access only to `python-api-dev`.
   Prod promotion needs read access to `python-api-dev` and write access to
   `python-api-prod`.

4. `aws-eks-python-cicd-prod-deploy` contains malformed ECR region ARNs
   (`ap-southeast` instead of `ap-southeast-1`). Correct the region and verify
   it has the expected Prod ECR repository permissions.

5. The Dev plan/apply/ECR/deploy role trust subjects must exactly match the
   GitHub Environment OIDC claim. The Prod roles must use
   `environment:prod`.

### Exact Prod plan policy

Use a managed or inline policy with no trailing spaces:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "TerraformState",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:ListBucket"
            ],
            "Resource": [
                "arn:aws:s3:::PROD_STATE_BUCKET",
                "arn:aws:s3:::PROD_STATE_BUCKET/aws-eks-python-cicd/prod/terraform.tfstate"
            ]
        },
        {
            "Sid": "TerraformLockRead",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:PutObject",
                "s3:DeleteObject"
            ],
            "Resource": "arn:aws:s3:::PROD_STATE_BUCKET/aws-eks-python-cicd/prod/terraform.tfstate.tflock"
        },
        {
            "Sid": "TerraformPlanRead",
            "Effect": "Allow",
            "Action": [
                "ec2:Describe*",
                "ecr:Describe*",
                "ecr:GetAuthorizationToken",
                "ecr:GetLifecyclePolicy",
                "ecr:ListImages",
                "ecr:ListTagsForResource",
                "eks:Describe*",
                "eks:List*",
                "iam:Get*",
                "iam:List*",
                "kms:Describe*",
                "kms:Get*",
                "kms:List*",
                "logs:Describe*",
                "logs:List*",
                "sts:GetCallerIdentity",
                "tag:GetResources"
            ],
            "Resource": "*"
        }
    ]
}
```

### Exact Prod apply state permissions

The Prod apply role must be able to read/write the Prod state object and lock:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "TerraformStateBucketList",
            "Effect": "Allow",
            "Action": "s3:ListBucket",
            "Resource": "arn:aws:s3:::PROD_STATE_BUCKET"
        },
        {
            "Sid": "TerraformStateFile",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:PutObject",
                "s3:DeleteObject"
            ],
            "Resource": "arn:aws:s3:::PROD_STATE_BUCKET/aws-eks-python-cicd/prod/terraform.tfstate"
        },
        {
            "Sid": "TerraformStateLock",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:PutObject",
                "s3:DeleteObject"
            ],
            "Resource": "arn:aws:s3:::PROD_STATE_BUCKET/aws-eks-python-cicd/prod/terraform.tfstate.tflock"
        }
    ]
}
```

Attach additional resource-management permissions for the Prod VPC, EKS,
ECR, IAM roles, CloudWatch Logs and OIDC provider resources. They must be
account/region/resource scoped for production. Do not attach
`AdministratorAccess`.

### Exact Prod ECR promotion policy

The `aws-eks-python-cicd-prod-ecr-push` role must have:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "ECRAuthorization",
            "Effect": "Allow",
            "Action": "ecr:GetAuthorizationToken",
            "Resource": "*"
        },
        {
            "Sid": "ReadDevImage",
            "Effect": "Allow",
            "Action": [
                "ecr:BatchCheckLayerAvailability",
                "ecr:BatchGetImage",
                "ecr:GetDownloadUrlForLayer"
            ],
            "Resource": "arn:aws:ecr:ap-southeast-1:ACCOUNT_ID:repository/python-api-dev"
        },
        {
            "Sid": "WriteProdImage",
            "Effect": "Allow",
            "Action": [
                "ecr:BatchCheckLayerAvailability",
                "ecr:CompleteLayerUpload",
                "ecr:GetDownloadUrlForLayer",
                "ecr:InitiateLayerUpload",
                "ecr:PutImage",
                "ecr:UploadLayerPart"
            ],
            "Resource": "arn:aws:ecr:ap-southeast-1:ACCOUNT_ID:repository/python-api-prod"
        }
    ]
}
```

### Exact Prod EKS deploy policy

The `aws-eks-python-cicd-prod-deploy` role needs EKS cluster description and
the matching Kubernetes namespace access entry:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "EKSDescribeProdCluster",
            "Effect": "Allow",
            "Action": "eks:DescribeCluster",
            "Resource": "arn:aws:eks:ap-southeast-1:ACCOUNT_ID:cluster/python-api-prod"
        }
    ]
}
```

The EKS access entry for this role must use
`AmazonEKSEditPolicy` with namespace scope `python-api`. It must not use
`AmazonEKSClusterAdminPolicy`.

## EKS access entries

Terraform creates named access entries:

- administrators receive `AmazonEKSClusterAdminPolicy` at cluster scope;
- deploy roles receive `AmazonEKSEditPolicy` at namespace scope;
- the application namespace is `python-api`.

The Dev and Prod deploy role ARNs are stored in their matching
`eks_deploy_role_arns` Terraform maps. Admin roles are stored in
`eks_admin_role_arns`. Meaningful keys are used for both maps.

Do not add Plan, ECR Push or Apply roles to the cluster-admin access entry.

## GitHub Environment configuration

Create `dev` and `prod` in **Settings -> Environments**.

### Dev environment variables

| Variable | Value |
|---|---|
| `AWS_REGION` | `ap-southeast-1` |
| `AWS_ROLE_ARN_PLAN` | Dev plan role ARN |
| `AWS_ROLE_ARN_APPLY` | Dev apply role ARN |
| `AWS_ROLE_ARN_ECR_PUSH` | Dev ECR push role ARN |
| `AWS_ROLE_ARN_EKS_DEPLOY` | Dev deploy role ARN |

### Dev environment secret

| Secret | Value |
|---|---|
| `TF_STATE_BUCKET` | Dev state bucket |

### Prod environment variables

| Variable | Value |
|---|---|
| `AWS_REGION` | `ap-southeast-1` |
| `AWS_ROLE_ARN_PLAN` | Prod plan role ARN |
| `AWS_ROLE_ARN_APPLY` | Prod apply role ARN |
| `AWS_ROLE_ARN_ECR_PUSH` | Prod ECR promotion role ARN |
| `AWS_ROLE_ARN_EKS_DEPLOY` | Prod deploy role ARN |

### Prod environment secrets

| Secret | Value |
|---|---|
| `TF_STATE_BUCKET` | Prod state bucket |
| `DEV_TF_STATE_BUCKET` | Dev state bucket, used to read Dev outputs |

Recommended environment protection:

- required reviewers for production apply/deploy/destroy;
- deployment branch restriction to `main`;
- required reviewers for Dev destroy;
- branch protection and required status checks on `dev` and `main`.

## Workflow behavior

### Dev

- PR targeting `dev`: application tests plus Terraform plan.
- Push to `dev`: Terraform apply and application deployment.
- Manual dispatch: can run plan or apply and application deployment.
- `dev-destroy.yml`: manual, requires `DESTROY-DEV`, only runs from `dev`.

### Production

- PR targeting `main`: application tests plus Terraform plan.
- Push to `main`: Terraform apply and production image promotion/deployment.
- Manual dispatch: test/build validation and approved-digest promotion.
- `prod-destroy.yml`: manual, requires `DESTROY-PROD`, only runs from `main`.

Pull requests never apply infrastructure or deploy applications.

## Kubernetes

Reusable manifests are in `k8s/`. Dev and Prod overlays set
`APP_ENV=dev` and `APP_ENV=prod`.

The Deployment includes:

- readiness, liveness and startup probes;
- CPU/memory requests and limits;
- non-root runtime;
- read-only root filesystem;
- dropped Linux capabilities;
- RuntimeDefault seccomp;
- rolling update with zero unavailable replicas;
- immutable digest-based image updates.

The Service remains `type: LoadBalancer` and creates an AWS Network Load
Balancer. No Ingress or IngressClass is included.

For a production internet-facing NLB, configure approved source CIDRs and
AWS security controls using the appropriate AWS/organization policy. The
repository does not assume a public source CIDR.

## Deploy sequence

### Dev

```bash
git checkout dev
git pull
# merge approved changes
git push origin dev
```

The Dev infrastructure workflow applies infrastructure. The Dev app workflow:

1. tests and builds;
2. pushes the commit-SHA image;
3. resolves the immutable digest;
4. deploys using the digest;
5. verifies rollout.

### Production

```bash
# merge dev into main using the repository's approved process
git checkout main
git pull
git push origin main
```

The Prod app workflow:

1. resolves the original Dev build SHA from the associated PR when available;
2. verifies the exact image digest in Dev ECR;
3. copies that digest to Prod ECR;
4. verifies the Prod digest matches;
5. deploys the digest to Prod EKS;
6. verifies rollout.

Manual promotion accepts an approved `sha256:...` digest.

## Verify

Dev:

```bash
aws eks update-kubeconfig --region ap-southeast-1 --name python-api-dev
kubectl get nodes
kubectl get pods,svc -n python-api
kubectl rollout status deployment/python-api -n python-api --timeout=5m
```

Prod:

```bash
aws eks update-kubeconfig --region ap-southeast-1 --name python-api-prod
kubectl get nodes
kubectl get pods,svc -n python-api
kubectl rollout status deployment/python-api -n python-api --timeout=5m
```

## Destroy

Destroy workflows are manual and environment-protected:

```text
dev-destroy.yml  -> type DESTROY-DEV
prod-destroy.yml -> type DESTROY-PROD
```

Before destroy:

- confirm AWS account and environment;
- confirm the expected Terraform state key;
- back up required data;
- obtain environment approval;
- verify no shared resources are in scope.

## Local validation

Run from the repository root:

```bash
pytest -q app/tests
docker build -t python-api:test .
terraform fmt -recursive
terraform fmt -check -recursive
terraform -chdir=terraform/bootstrap init -backend=false
terraform -chdir=terraform/bootstrap validate
terraform -chdir=terraform/environments/dev init -backend=false
terraform -chdir=terraform/environments/dev validate
terraform -chdir=terraform/environments/prod init -backend=false
terraform -chdir=terraform/environments/prod validate
kubectl kustomize k8s/overlays/dev
kubectl kustomize k8s/overlays/prod
```

Do not run `terraform apply` or `terraform destroy` as part of local validation.

## Manual AWS and GitHub setup

The repository contains configuration and exact IAM policy guidance, but the
following cannot and should not be performed by this repository:

- creating IAM roles and OIDC trust relationships;
- creating GitHub Environments and protection rules;
- setting GitHub variables/secrets;
- configuring AWS account-specific public API CIDRs;
- approving production deployments;
- applying or destroying AWS infrastructure.

Before production:

- replace broad Terraform apply permissions with account/resource-scoped policies;
- restrict EKS public endpoint CIDRs;
- restrict the NLB source CIDRs;
- use multi-AZ NAT;
- add autoscaling and PodDisruptionBudget;
- add centralized logging, metrics and alerting;
- use AWS Secrets Manager or an approved secret manager;
- scan and sign images;
- pin third-party GitHub Actions to full commit SHAs.
