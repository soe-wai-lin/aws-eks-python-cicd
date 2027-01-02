# GitHub Actions IAM roles and policies

Create these roles per environment:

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

Replace all placeholders with account-specific values:

- `ACCOUNT_ID`
- `REGION`
- `DEV_STATE_BUCKET`
- `PROD_STATE_BUCKET`
- `REPOSITORY_OWNER`
- `REPOSITORY_OWNER_ID`
- `REPOSITORY_NAME`
- `REPOSITORY_ID`

## GitHub OIDC trust policy

The repository OIDC subject includes GitHub numeric owner and repository IDs:

```text
repo:REPOSITORY_OWNER@REPOSITORY_OWNER_ID/REPOSITORY_NAME@REPOSITORY_ID:environment:ENVIRONMENT
```

Use this trust policy for every role in the matching environment:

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

For production, change only the subject environment:

```text
repo:REPOSITORY_OWNER@REPOSITORY_OWNER_ID/REPOSITORY_NAME@REPOSITORY_ID:environment:prod
```

Do not use the generic `repo:OWNER/REPOSITORY:environment:ENVIRONMENT` subject
unless that exact subject is the one produced by your GitHub Actions OIDC
token.

## Dev roles: verified reference policies

The Dev policies below are the working reference. Prod policies should follow
the same structure, changing environment-specific values and adding the
cross-repository ECR read/write requirements for promotion.

### Dev plan role

Role:

```text
aws-eks-python-cicd-dev-plan
```

Policy:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "TerraformStateBucketList",
            "Effect": "Allow",
            "Action": "s3:ListBucket",
            "Resource": "arn:aws:s3:::DEV_STATE_BUCKET"
        },
        {
            "Sid": "TerraformStateRead",
            "Effect": "Allow",
            "Action": "s3:GetObject",
            "Resource": "arn:aws:s3:::DEV_STATE_BUCKET/aws-eks-python-cicd/dev/terraform.tfstate"
        },
        {
            "Sid": "TerraformLockManagement",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:PutObject",
                "s3:DeleteObject"
            ],
            "Resource": "arn:aws:s3:::DEV_STATE_BUCKET/aws-eks-python-cicd/dev/terraform.tfstate.tflock"
        },
        {
            "Sid": "TerraformPlanRead",
            "Effect": "Allow",
            "Action": [
                "ec2:Describe*",
                "ecr:Describe*",
                "ecr:GetAuthorizationToken",
                "ecr:ListTagsForResource",
                "ecr:GetLifecyclePolicy",
                "ecr:ListImages",
                "eks:Describe*",
                "eks:List*",
                "iam:Get*",
                "iam:List*",
                "logs:Describe*",
                "logs:List*",
                "kms:Describe*",
                "kms:Get*",
                "kms:List*",
                "ssm:GetParameter",
                "sts:GetCallerIdentity",
                "tag:GetResources"
            ],
            "Resource": "*"
        }
    ]
}
```

### Dev apply role

Role:

```text
aws-eks-python-cicd-dev-apply
```

Policy:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "TerraformStateBucketList",
            "Effect": "Allow",
            "Action": "s3:ListBucket",
            "Resource": "arn:aws:s3:::DEV_STATE_BUCKET"
        },
        {
            "Sid": "TerraformStateFile",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:PutObject",
                "s3:DeleteObject"
            ],
            "Resource": "arn:aws:s3:::DEV_STATE_BUCKET/aws-eks-python-cicd/dev/terraform.tfstate"
        },
        {
            "Sid": "TerraformStateLock",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:PutObject",
                "s3:DeleteObject"
            ],
            "Resource": "arn:aws:s3:::DEV_STATE_BUCKET/aws-eks-python-cicd/dev/terraform.tfstate.tflock"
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
                "ssm:GetParameter",
                "sts:GetCallerIdentity",
                "tag:*"
            ],
            "Resource": "*"
        },
        {
            "Sid": "ManageEKSOpenIDConnectProvider",
            "Effect": "Allow",
            "Action": [
                "iam:CreateOpenIDConnectProvider",
                "iam:DeleteOpenIDConnectProvider",
                "iam:GetOpenIDConnectProvider",
                "iam:TagOpenIDConnectProvider",
                "iam:UntagOpenIDConnectProvider",
                "iam:UpdateOpenIDConnectProviderThumbprint",
                "iam:AddClientIDToOpenIDConnectProvider",
                "iam:RemoveClientIDFromOpenIDConnectProvider"
            ],
            "Resource": "arn:aws:iam::ACCOUNT_ID:oidc-provider/oidc.eks.REGION.amazonaws.com/id/*"
        }
    ]
}
```

### Dev ECR push role

Role:

```text
aws-eks-python-cicd-dev-ecr-push
```

Policy:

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

### Dev EKS deploy role

Role:

```text
aws-eks-python-cicd-dev-deploy
```

Policy:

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
            "Sid": "ECRDevPullPush",
            "Effect": "Allow",
            "Action": [
                "ecr:BatchCheckLayerAvailability",
                "ecr:BatchGetImage",
                "ecr:GetDownloadUrlForLayer",
                "ecr:CompleteLayerUpload",
                "ecr:InitiateLayerUpload",
                "ecr:PutImage",
                "ecr:UploadLayerPart"
            ],
            "Resource": "arn:aws:ecr:REGION:ACCOUNT_ID:repository/python-api-dev"
        },
        {
            "Sid": "EKSDescribeDevCluster",
            "Effect": "Allow",
            "Action": [
                "eks:DescribeCluster"
            ],
            "Resource": "arn:aws:eks:REGION:ACCOUNT_ID:cluster/python-api-dev"
        }
    ]
}
```

The Dev deploy role also needs an EKS access entry with
`AmazonEKSEditPolicy` at namespace scope `python-api`. It must not receive
`AmazonEKSClusterAdminPolicy`.

## Prod roles: Dev policy structure with Prod substitutions

Prod uses the same role structure and policy shape as Dev:

```text
aws-eks-python-cicd-prod-plan
aws-eks-python-cicd-prod-apply
aws-eks-python-cicd-prod-ecr-push
aws-eks-python-cicd-prod-deploy
```

For the Prod plan and apply roles, make these substitutions in the matching
Dev policy:

```text
DEV_STATE_BUCKET -> PROD_STATE_BUCKET
dev/terraform.tfstate -> prod/terraform.tfstate
dev/terraform.tfstate.tflock -> prod/terraform.tfstate.tflock
environment:dev -> environment:prod
```

The Prod plan policy is therefore the Dev plan policy with:

- `DEV_STATE_BUCKET` replaced by `PROD_STATE_BUCKET`;
- `dev/terraform.tfstate` replaced by `prod/terraform.tfstate`;
- the lock key replaced with the Prod lock key.

The Prod apply policy is therefore the Dev apply policy with:

- `DEV_STATE_BUCKET` replaced by `PROD_STATE_BUCKET`;
- `dev/terraform.tfstate` replaced by `prod/terraform.tfstate`;
- the lock key replaced with the Prod lock key;
- environment-specific resource names/prefixes replaced with Prod names.

### Prod ECR push/promotion role

The Prod ECR role is not the Dev policy unchanged. It must read the Dev image
and write the Prod image:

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
            "Resource": "arn:aws:ecr:REGION:ACCOUNT_ID:repository/python-api-dev"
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
            "Resource": "arn:aws:ecr:REGION:ACCOUNT_ID:repository/python-api-prod"
        }
    ]
}
```

### Prod EKS deploy role

The Prod deploy role follows the Dev deploy policy shape:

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
            "Sid": "ECRProdPull",
            "Effect": "Allow",
            "Action": [
                "ecr:BatchCheckLayerAvailability",
                "ecr:BatchGetImage",
                "ecr:GetDownloadUrlForLayer"
            ],
            "Resource": "arn:aws:ecr:REGION:ACCOUNT_ID:repository/python-api-prod"
        },
        {
            "Sid": "EKSDescribeProdCluster",
            "Effect": "Allow",
            "Action": "eks:DescribeCluster",
            "Resource": "arn:aws:eks:REGION:ACCOUNT_ID:cluster/python-api-prod"
        }
    ]
}
```

The Prod deploy role needs an EKS access entry with
`AmazonEKSEditPolicy` at namespace scope `python-api`. It must not receive
`AmazonEKSClusterAdminPolicy`.

## GitHub Environment variables

The workflows expect these environment variables:

```text
AWS_ROLE_ARN_PLAN
AWS_ROLE_ARN_APPLY
AWS_ROLE_ARN_ECR_PUSH
AWS_ROLE_ARN_EKS_DEPLOY
```

Prod promotion also requires `DEV_TF_STATE_BUCKET` in the Prod Environment
because the workflow reads Dev Terraform outputs.

Do not attach AdministratorAccess or static AWS keys to these roles.
