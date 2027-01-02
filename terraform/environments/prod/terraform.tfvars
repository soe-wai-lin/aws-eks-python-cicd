aws_region         = "ap-southeast-1"
project_name       = "python-api"
environment        = "prod"
kubernetes_version = "1.36"
vpc_cidr           = "10.60.0.0/16"
availability_zones = ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"]
public_subnets     = ["10.60.0.0/24", "10.60.1.0/24", "10.60.2.0/24"]
private_subnets    = ["10.60.10.0/24", "10.60.11.0/24", "10.60.12.0/24"]
node_instance_type = "t3.medium"
node_desired_size  = 2
node_min_size      = 2
node_max_size      = 4

eks_admin_role_arns = {
  human_admin = "arn:aws:iam::191159496864:user/swlmgmt01"
}

eks_deploy_role_arns = {
  github_actions_deploy = "arn:aws:iam::191159496864:role/aws-eks-python-cicd-prod-deploy"
}
