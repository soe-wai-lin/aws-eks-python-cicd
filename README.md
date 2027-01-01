# Python API on AWS EKS — GitHub Actions CI/CD

A starter end-to-end pipeline based on the supplied project structure:
Python → Docker → GitHub Actions → Amazon ECR → Terraform → Amazon EKS.

## 1. Repository structure

```text
project-root/
├── .github/workflows/
│   ├── dev-app-deploy.yml
│   ├── dev-infrastructure.yml
│   ├── dev-destroy.yml
│   ├── prod-app-deploy.yml
│   ├── prod-infrastructure.yml
│   └── prod-destroy.yml
├── app/
│   ├── src/main.py
│   ├── tests/test_app.py
│   └── requirements.txt
├── k8s/
│   ├── namespace.yaml
│   ├── configmap.yaml
│   ├── deployment.yaml
│   ├── service.yaml
│   └── ingress.yaml.example
├── terraform/
│   ├── bootstrap/                 # GitHub OIDC role + state bucket
│   ├── modules/
│   │   ├── network/
│   │   ├── eks/
│   │   └── ecr/
│   └── environments/
│       ├── dev/
│       └── prod/
├── Dockerfile
├── .dockerignore
├── .gitignore
└── README.md
```

## 2. What gets created in AWS

- VPC with public and private subnets across two Availability Zones.
- NAT gateway (single NAT for this starter; production can use one per AZ).
- Amazon EKS control plane and managed node group in private subnets.
- Amazon ECR repository with scan-on-push and image lifecycle policy.
- S3 bucket for versioned Terraform state (created by bootstrap).

The Kubernetes Service is `LoadBalancer`, so EKS provisions an AWS load balancer for the application. The optional ALB Ingress example requires AWS Load Balancer Controller setup and is not applied by default.

## 3. Prerequisites

- AWS account with permissions to create IAM, VPC, EKS, ECR and S3 resources.
- AWS CLI v2, Terraform >= 1.10, kubectl, Docker and Git.
- A GitHub repository containing this project.
- A globally unique S3 bucket name for Terraform state.

Choose a supported EKS Kubernetes version in `terraform/environments/*/terraform.tfvars` before deployment. The sample uses `1.36` to match the example cluster version in this project context; verify that this version is currently offered by EKS in your selected region before applying.

## 4. Bootstrap GitHub OIDC and Terraform state

Run once from a trusted admin workstation. This is a separate bootstrap state and uses your local AWS credentials.

```bash
aws configure                 # or use your existing AWS SSO profile
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars: set your GitHub OWNER/REPOSITORY and unique bucket name.
terraform init
terraform plan
terraform apply
terraform output
```

Record:
- `github_actions_role_arn`
- `tf_state_bucket`

The bootstrap creates an IAM role trusted only by the `main` branch of the repository. It attaches `AdministratorAccess` to keep this learning example functional. **Do not use that broad policy as-is in production.** Replace it with a least-privilege policy scoped to the Terraform resources, ECR push and EKS deployment permissions. Protect the `main` branch and GitHub environment.

If your AWS account already has the GitHub OIDC provider, import or reuse it instead of creating a duplicate provider.

## 5. Configure GitHub Actions environment settings

Create GitHub Environments named `dev` and `prod` under **Settings → Environments**.
For each environment, configure:

Environment variables:
- `AWS_REGION` = `ap-southeast-1`
- `AWS_ROLE_ARN_PLAN` = ARN of the environment Terraform plan role
- `AWS_ROLE_ARN_APPLY` = ARN of the environment Terraform apply role

Environment secrets:
- `TF_STATE_BUCKET` = name of the S3 bucket that stores environment Terraform state

Use separate AWS accounts or isolated AWS resource prefixes and separate state keys for dev and prod.

Configure required reviewers or branch restrictions for `dev` and `prod` as appropriate. The plan role and apply role must both trust GitHub Actions through OIDC and allow the workflow's repository/environment subject. For example:

```text
repo:soe-wai-lin/aws-eks-python-cicd:environment:dev
repo:soe-wai-lin/aws-eks-python-cicd:environment:prod
```

No AWS access key or secret key is stored in GitHub. The workflow receives short-lived AWS credentials through OIDC.

## 6. Deploy

Review `terraform/environments/dev/terraform.tfvars` and `terraform/environments/prod/terraform.tfvars`, then push Terraform or application changes to `main`:

```bash
git add .
git commit -m "Add Python API CI/CD pipeline"
git push origin main
```

The workflows are intentionally separate:

- `dev-infrastructure.yml` and `prod-infrastructure.yml` validate and plan Terraform on pull requests. A push to `main` or a manual apply runs plan/apply using the matching environment.
- `dev-app-deploy.yml` and `prod-app-deploy.yml` run Python tests and a Docker build on pull requests. A push to `main` or manual run deploys the commit-SHA image to EKS using the matching environment.
- `dev-destroy.yml` and `prod-destroy.yml` are separate manually triggered, confirmation-gated destroy workflows.

Application deployment reads ECR and EKS outputs from Terraform state rather than provisioning infrastructure. This prevents an application-only change from implicitly modifying infrastructure.

The prod Terraform configuration uses the same structure as dev, with `t3.medium` worker nodes and an independent `prod` state key and environment.

The first run can take several minutes while EKS and its node group are created.

### Dev environment assessment

The current configuration is a good starter best practice for a single development environment: GitHub Actions environment scoping, OIDC without stored AWS keys, separate plan and apply roles, PR validation, remote Terraform state locking, immutable commit-SHA images, and separate infrastructure/application workflows.

For a production-grade setup, also add branch protection with required status checks and reviews, least-privilege AWS policies, action SHA pinning, environment-specific state and credentials, change approvals for apply/deploy, and a policy for coordinating infrastructure and application releases. For dev, automatic apply/deploy may remain appropriate if the environment is explicitly protected and disposable.

## 7. Verify

After the workflow succeeds, configure kubectl locally:

```bash
aws eks update-kubeconfig --region ap-southeast-1 --name python-api-dev
kubectl get nodes
kubectl get all -n python-api
kubectl get svc python-api -n python-api
```

Wait for the Service external address:

```bash
kubectl get svc python-api -n python-api -w
```

Then test it:

```bash
curl http://<EXTERNAL-ADDRESS>/
curl http://<EXTERNAL-ADDRESS>/healthz
curl http://<EXTERNAL-ADDRESS>/readyz
```

The application returns JSON with its service name, environment and version.

## 8. Environments

`staging/terraform.tfvars` and `prod/terraform.tfvars` are example configuration values. They are not deployed by the included workflow. To add them safely:

- Create separate GitHub Actions environments (`staging`, `prod`).
- Use separate Terraform state keys, e.g. `python-api/staging/terraform.tfstate`.
- Set distinct VPC CIDRs and cluster names.
- Add approval gates for production.
- Use a separate workflow/job per environment or a reviewed environment matrix.
- Do not deploy production merely by changing a variable in the dev workflow.

For production, use multi-AZ NAT, private EKS API access where operationally possible, autoscaling, PodDisruptionBudgets, resource quotas, centralized logging/metrics, image signing/scanning, secret management and a controlled promotion process.

## 9. Important operational and security notes

- The sample EKS API endpoint is public and private. Restrict public endpoint CIDRs before production use.
- The sample uses one NAT gateway to reduce cost; it is a single-AZ dependency.
- EKS worker nodes are private. The EKS module grants the Terraform cluster creator admin access; ensure the GitHub role is the intended cluster creator.
- The Kubernetes Service of type `LoadBalancer` creates an internet-facing AWS load balancer by default in many standard configurations. Review annotations and subnet exposure before production.
- Do not commit secrets. Use AWS Secrets Manager / External Secrets or the Secrets Store CSI driver for application secrets.
- `latest` is pushed for convenience, but Kubernetes deploys the immutable commit-SHA tag.
- The workflow deploys the unique Git commit-SHA tag; the repository also allows the convenience `latest` tag to be updated.
- Review and pin GitHub Actions to full commit SHAs for a hardened supply chain.
- Run `terraform plan` and require approval for production changes.
- Terraform destroy is intentionally manual and requires typing `DESTROY-DEV`.

## 10. Local development

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r app/requirements.txt
pip install pytest
pytest -q app/tests
python app/src/main.py
```

Or run the container:

```bash
docker build -t python-api:local .
docker run --rm -p 8080:8080 python-api:local
curl http://localhost:8080/healthz
```

## 11. Terraform commands

```bash
cd terraform/environments/dev
terraform init \
  -backend-config="bucket=YOUR_STATE_BUCKET" \
  -backend-config="key=python-api/dev/terraform.tfstate" \
  -backend-config="region=ap-southeast-1" \
  -backend-config="encrypt=true" \
  -backend-config="use_lockfile=true"

terraform fmt -recursive
terraform validate
terraform plan -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars
```

For the initial setup, the CI workflow performs the Terraform apply automatically after tests pass. Treat that as a convenience for a dev sandbox, not an approval model for production.
