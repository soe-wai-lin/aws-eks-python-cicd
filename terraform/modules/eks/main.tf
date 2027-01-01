
data "aws_subnet" "first_private" {
  id = var.private_subnet_ids[0]
}

# module "eks" {
#   source  = "terraform-aws-modules/eks/aws"
#   version = "21.31.0"

#   name               = var.cluster_name
#   kubernetes_version = var.cluster_version

#   # EKS API endpoint access
#   endpoint_public_access  = true
#   endpoint_private_access = true

#   # Grant the Terraform execution identity cluster administrator access
#   enable_cluster_creator_admin_permissions = true

#   # Networking
#   vpc_id     = data.aws_subnet.first_private.vpc_id
#   subnet_ids = var.private_subnet_ids

#   # Managed Node Group
#   eks_managed_node_groups = {
#     default = {
#       name           = "${var.cluster_name}-nodes"
#       instance_types = [var.node_instance_type]

#       min_size     = var.min_size
#       max_size     = var.max_size
#       desired_size = var.desired_size
#     }
#   }

#   tags = {
#     Project   = var.cluster_name
#     ManagedBy = "Terraform"
#   }
# }


module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.31.0"

  name                                     = var.cluster_name
  kubernetes_version                       = var.cluster_version
  endpoint_public_access                   = true
  enable_cluster_creator_admin_permissions = true
  enable_irsa                              = true

  addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
      most_recent    = true
      configuration_values = jsonencode({
        env = {
          ENABLE_POD_ENI                    = "true"
          ENABLE_PREFIX_DELEGATION          = "true"
          POD_SECURITY_GROUP_ENFORCING_MODE = "standard"
        }
        nodeAgent = {
          enablePolicyEventLogs = "true"
        }
        enableNetworkPolicy = "true"
      })
    }
  }

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  #   # Networking
  #   vpc_id     = data.aws_subnet.first_private.vpc_id
  #   subnet_ids = var.private_subnet_ids

  create_security_group      = false
  create_node_security_group = false
}

# output "cluster_name" {
#   description = "EKS cluster name"
#   value       = module.eks.cluster_name
# }

# output "cluster_endpoint" {
#   description = "EKS cluster API endpoint"
#   value       = module.eks.cluster_endpoint
# }

# output "cluster_certificate_authority_data" {
#   description = "EKS cluster certificate authority data"
#   value       = module.eks.cluster_certificate_authority_data
# }

# output "cluster_security_group_id" {
#   description = "EKS cluster security group ID"
#   value       = module.eks.cluster_security_group_id
# }
