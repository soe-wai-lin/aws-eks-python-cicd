variable "aws_region" {
  type    = string
  default = "ap-southeast-1"
}
variable "name" {
  type    = string
  default = "python-api"
}
variable "github_repository" {
  description = "GitHub repository in OWNER/REPOSITORY format"
  type        = string
}
variable "dev_tf_state_bucket" {
  description = "Globally unique S3 bucket name for Dev Terraform state"
  type        = string
}

variable "prod_tf_state_bucket" {
  description = "Globally unique S3 bucket name for Production Terraform state"
  type        = string
}
