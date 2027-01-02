variable "aws_region" { type = string }
variable "project_name" { type = string }
variable "environment" { type = string }
variable "kubernetes_version" { type = string }
variable "vpc_cidr" { type = string }
variable "availability_zones" { type = list(string) }
variable "public_subnets" { type = list(string) }
variable "private_subnets" { type = list(string) }
variable "node_instance_type" { type = string }
variable "node_desired_size" { type = number }
variable "node_min_size" { type = number }
variable "node_max_size" { type = number }
variable "eks_admin_role_arns" {
  type    = map(string)
  default = {}
}

variable "eks_deploy_role_arns" {
  type    = map(string)
  default = {}
}
