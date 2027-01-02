variable "cluster_name" { type = string }
variable "environment" { type = string }
variable "cluster_version" { type = string }
variable "vpc_id" { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "public_subnet_ids" { type = list(string) }
variable "node_instance_type" { type = string }
variable "desired_size" { type = number }
variable "min_size" { type = number }
variable "max_size" { type = number }
variable "eks_admin_role_arns" {
  description = "Named IAM principal ARNs that receive AmazonEKSClusterAdminPolicy"
  type        = map(string)
  default     = {}
}

variable "eks_deploy_role_arns" {
  description = "Named IAM principal ARNs that receive namespace-scoped edit access"
  type        = map(string)
  default     = {}
}

variable "application_namespace" {
  description = "Kubernetes namespace used by the application deployment role"
  type        = string
  default     = "python-api"
}