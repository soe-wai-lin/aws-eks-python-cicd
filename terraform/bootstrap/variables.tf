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
variable "tf_state_bucket" {
  description = "Globally unique S3 bucket name for Terraform state"
  type        = string
}
