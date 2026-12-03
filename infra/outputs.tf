output "cluster_name" { value = module.eks.cluster_name }
output "region" { value = var.region }
output "vpc_id" { value = module.vpc.vpc_id }
output "alumno" { value = var.alumno }
output "ecr_registry" { value = split("/", aws_ecr_repository.app["andes-api"].repository_url)[0] }
output "github_role_arn" { value = aws_iam_role.github.arn }
output "configure_kubectl" { value = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}" }
