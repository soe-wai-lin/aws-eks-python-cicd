module "network" {
  source = "../../modules/network"

  name               = "${var.project_name}-${var.environment}"
  environment        = var.environment
  vpc_cidr           = var.vpc_cidr
  availability_zones = var.availability_zones
  public_subnets     = var.public_subnets
  private_subnets    = var.private_subnets
}

module "eks" {
  source = "../../modules/eks"

  cluster_name          = "${var.project_name}-${var.environment}"
  environment           = var.environment
  cluster_version       = var.kubernetes_version
  vpc_id                = module.network.vpc_id
  private_subnet_ids    = module.network.private_subnet_ids
  public_subnet_ids     = module.network.public_subnet_ids
  node_instance_type    = var.node_instance_type
  desired_size          = var.node_desired_size
  min_size              = var.node_min_size
  max_size              = var.node_max_size
  eks_admin_role_arns   = var.eks_admin_role_arns
  eks_deploy_role_arns  = var.eks_deploy_role_arns
  application_namespace = "python-api"
}

module "ecr" {
  source = "../../modules/ecr"

  repository_name = "${var.project_name}-${var.environment}"
  environment     = var.environment
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "ecr_repository_url" {
  value = module.ecr.repository_url
}
