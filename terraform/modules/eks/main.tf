
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.31.0"

  name               = var.cluster_name
  kubernetes_version = var.cluster_version

  # EKS API endpoint
  endpoint_public_access  = true
  endpoint_private_access = true

  # Restrict public API access to trusted IPs in production
  # endpoint_public_access_cidrs = var.endpoint_public_access_cidrs

  enable_cluster_creator_admin_permissions = false
  enable_irsa                              = true

  access_entries = merge(
    {
      for key, arn in var.eks_admin_role_arns :
      key => {
        principal_arn = arn

        policy_associations = {
          admin = {
            policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

            access_scope = {
              type = "cluster"
            }
          }
        }
      }
    },
    {
      for key, arn in var.eks_deploy_role_arns :
      key => {
        principal_arn = arn

        policy_associations = {
          admin = {
            policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

            access_scope = {
              type = "cluster"
            }
          }
        }
      }
    },
    # {
    #   for key, arn in var.eks_deploy_role_arns :
    #   key => {
    #     principal_arn = arn

    #     policy_associations = {
    #       namespace_edit = {
    #         policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"

    #         access_scope = {
    #           type       = "namespace"
    #           namespaces = [var.application_namespace]
    #         }
    #       }
    #     }
    #   }
    # }
  )

  # Networking
  vpc_id     = var.vpc_id
  subnet_ids = var.private_subnet_ids

  # EKS Add-ons
  addons = {
    coredns = {}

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

  # Managed Node Groups
  eks_managed_node_groups = {
    default = {
      name           = "${var.cluster_name}-nodes"
      instance_types = [var.node_instance_type]

      min_size     = var.min_size
      max_size     = var.max_size
      desired_size = var.desired_size
    }
  }

  # Let the EKS module create its security groups
  create_security_group      = true
  create_node_security_group = true

  tags = {
    Project     = var.cluster_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS cluster API endpoint"
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "EKS cluster certificate authority data"
  value       = module.eks.cluster_certificate_authority_data
}

output "cluster_security_group_id" {
  description = "EKS cluster security group ID"
  value       = module.eks.cluster_security_group_id
}

output "oidc_provider_arn" {
  description = "EKS OIDC provider ARN"
  value       = module.eks.oidc_provider_arn
}
