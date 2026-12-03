variable "region" {
  type    = string
  default = "us-east-1"
}
variable "apellido" {
  description = "Surname used in the cluster name"
  type        = string
  default     = "felix"
}
variable "alumno" {
  description = "Value of the Alumno tag (apellido-nombre)"
  type        = string
  default     = "felix-ana"
}
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}
variable "kubernetes_version" {
  description = "EKS version in standard support"
  type        = string
  default     = "1.36"
}
variable "node_instance_type" {
  type    = string
  default = "c7i-flex.large"
  validation {
    condition     = contains(["c7i-flex.large", "t3.small"], var.node_instance_type)
    error_message = "Only c7i-flex.large or t3.small are allowed."
  }
}
variable "node_desired_size" {
  type    = number
  default = 2
}
variable "budget_email" {
  description = "Where the 10 USD budget alert is sent"
  type        = string
}
variable "github_owner" {
  type    = string
  default = "anafelix21"
}
variable "github_owner_id" {
  type    = string
  default = "224362049"
}
variable "github_repo" {
  type    = string
  default = "s09_tarea"
}
variable "github_repo_id" {
  type    = string
  default = "1482330395"
}
variable "lbc_chart_version" {
  type    = string
  default = "3.7.0"
}
variable "metrics_server_chart_version" {
  type    = string
  default = "3.14.0"
}
