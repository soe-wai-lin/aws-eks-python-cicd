# GitHub Actions IAM setup

Create the following four roles per environment:

```text
aws-eks-python-cicd-dev-plan
aws-eks-python-cicd-dev-apply
aws-eks-python-cicd-dev-ecr-push
aws-eks-python-cicd-dev-deploy
aws-eks-python-cicd-prod-plan
aws-eks-python-cicd-prod-apply
aws-eks-python-cicd-prod-ecr-push
aws-eks-python-cicd-prod-deploy
```

The following is a sample trust policy format. Replace `ACCOUNT_ID`,
`REPOSITORY_OWNER`, `REPOSITORY_NAME`, `REPOSITORY_OWNER_ID`,
`REPOSITORY_ID` and `environment` with your own values:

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

For production roles, use the same policy with
`environment:prod` in `token.actions.githubusercontent.com:sub`.

The repository OIDC subject format includes GitHub numeric owner and
repository IDs:

```text
repo:REPOSITORY_OWNER@REPOSITORY_OWNER_ID/REPOSITORY_NAME@REPOSITORY_ID:environment:dev
```

Find these values from GitHub's repository metadata/API or the OIDC claim
shown by GitHub Actions. Do not omit `@OWNER_ID` or `@REPOSITORY_ID`.

The existing AWS roles use the numeric repository subject format. The generic
`repo:OWNER/REPOSITORY:environment:ENVIRONMENT` subject is not the format used
by the currently configured roles.

## Observed role and policy corrections

The following issues were found in the existing AWS IAM configuration:

1. `aws-eks-python-cicd-prod-plan`
   - trailing spaces exist in the S3 ARNs;
   - the state object points to the Dev state key;
   - use the Prod bucket and
     `aws-eks-python-cicd/prod/terraform.tfstate`.

2. `aws-eks-python-cicd-prod-apply`
   - no attached or inline permissions are present;
   - attach the Prod apply policy described below.

3. `aws-eks-python-cicd-prod-ecr-push`
   - grants access only to `python-api-dev`;
   - add read access to `python-api-dev` and write access to
     `python-api-prod`.

4. `aws-eks-python-cicd-prod-deploy`
   - ECR ARNs contain malformed region `ap-southeast`;
   - replace them with `ap-southeast-1`.

The Dev and Prod role trust policies must match their respective GitHub
Environment OIDC subjects. No role should receive static AWS access keys.

## Exact Prod plan policy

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

## Exact Prod apply state policy

The Prod apply role must read/write the Prod state object and lock:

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
ECR, IAM roles, CloudWatch Logs and OIDC provider resources. Scope them to the
Prod account, region and resource prefixes. Do not attach
`AdministratorAccess`.

## Exact Prod ECR promotion policy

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

## Exact Prod EKS deploy policy

The `aws-eks-python-cicd-prod-deploy` role needs EKS cluster description:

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

The corresponding EKS access entry must grant
`AmazonEKSEditPolicy` at namespace scope `python-api`. It must not grant
`AmazonEKSClusterAdminPolicy`.

The plan, apply, ECR push and deploy role names are environment variables in
GitHub:

```text
AWS_ROLE_ARN_PLAN
AWS_ROLE_ARN_APPLY
AWS_ROLE_ARN_ECR_PUSH
AWS_ROLE_ARN_EKS_DEPLOY
```

Prod promotion also requires `DEV_TF_STATE_BUCKET` in the prod environment.

## Terraform plan role

Attach the following actions to the plan role. State access must point to the
environment bucket and key; read-only AWS resource APIs are required for
Terraform refresh/plan.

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
        "arn:aws:s3:::STATE_BUCKET",
        "arn:aws:s3:::STATE_BUCKET/aws-eks-python-cicd/ENVIRONMENT/terraform.tfstate"
      ]
    },
    {
      "Sid": "TerraformPlanRead",
      "Effect": "Allow",
      "Action": [
        "ec2:Describe*",
        "ecr:Describe*",
        "ecr:GetAuthorizationToken",
        "ecr:ListTagsForResource",
        "eks:Describe*",
        "eks:List*",
        "iam:Get*",
        "iam:List*",
        "logs:Describe*",
        "logs:List*",
        "kms:Describe*",
        "kms:Get*",
        "kms:List*",
        "sts:GetCallerIdentity",
        "tag:GetResources"
      ],
      "Resource": "*"
    }
  ]
}
```

## Terraform apply role

Use a custom policy containing only the actions needed for this repository.
Resource ARNs should be narrowed to the environment account, region and
resource prefixes. A practical baseline is:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "TerraformState",
      "Effect": "Allow",
      "Action": [
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject",
        "s3:ListBucket"
      ],
      "Resource": [
        "arn:aws:s3:::STATE_BUCKET",
        "arn:aws:s3:::STATE_BUCKET/aws-eks-python-cicd/ENVIRONMENT/terraform.tfstate",
        "arn:aws:s3:::STATE_BUCKET/aws-eks-python-cicd/ENVIRONMENT/terraform.tfstate.tflock"
      ]
    },
    {
      "Sid": "TerraformResourceManagement",
      "Effect": "Allow",
      "Action": [
        "ec2:*",
        "ecr:*",
        "eks:*",
        "iam:AddRoleToInstanceProfile",
        "iam:AttachRolePolicy",
        "iam:CreateInstanceProfile",
        "iam:CreatePolicy",
        "iam:CreateRole",
        "iam:DeleteInstanceProfile",
        "iam:DeletePolicy",
        "iam:DeletePolicyVersion",
        "iam:DeleteRole",
        "iam:DetachRolePolicy",
        "iam:Get*",
        "iam:List*",
        "iam:PassRole",
        "iam:PutRolePolicy",
        "iam:RemoveRoleFromInstanceProfile",
        "iam:Tag*",
        "iam:Untag*",
        "iam:UpdateAssumeRolePolicy",
        "iam:UpdateRole",
        "kms:*",
        "logs:*",
        "sts:GetCallerIdentity",
        "tag:*"
      ],
      "Resource": "*"
    }
  ]
}
```

This policy is intentionally explicit for the Terraform resources used by the
repository, but `Resource: "*"` remains on APIs that do not support narrow
resource ARNs. Further constrain actions and resources for production.

## ECR push role

Dev:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "ecr:GetAuthorizationToken",
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:CompleteLayerUpload",
        "ecr:GetDownloadUrlForLayer",
        "ecr:InitiateLayerUpload",
        "ecr:PutImage",
        "ecr:UploadLayerPart"
      ],
      "Resource": "arn:aws:ecr:REGION:ACCOUNT_ID:repository/python-api-dev"
    }
  ]
}
```

Prod promotion requires read access to `python-api-dev` and write access to
`python-api-prod`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "ecr:GetAuthorizationToken",
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer"
      ],
      "Resource": "arn:aws:ecr:REGION:ACCOUNT_ID:repository/python-api-dev"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:CompleteLayerUpload",
        "ecr:GetDownloadUrlForLayer",
        "ecr:InitiateLayerUpload",
        "ecr:PutImage",
        "ecr:UploadLayerPart"
      ],
      "Resource": "arn:aws:ecr:REGION:ACCOUNT_ID:repository/python-api-prod"
    }
  ]
}
```

## EKS deploy role

The deploy role receives namespace-scoped `AmazonEKSEditPolicy` through an
Terraform access entry. Its AWS IAM policy only needs EKS discovery and
credential generation:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "eks:DescribeCluster",
        "sts:GetCallerIdentity"
      ],
      "Resource": "arn:aws:eks:REGION:ACCOUNT_ID:cluster/python-api-ENVIRONMENT"
    }
  ]
}
```

The Terraform access entry must use the deploy role ARN with:

```text
policy: AmazonEKSEditPolicy
scope: namespace
namespace: python-api
```

The deploy role must not receive `AmazonEKSClusterAdminPolicy`.
