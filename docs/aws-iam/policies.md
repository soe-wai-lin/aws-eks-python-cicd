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
