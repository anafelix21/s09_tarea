data "aws_availability_zones" "available" {
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  cluster_name = "andes-eks-${var.apellido}"
  azs          = slice(data.aws_availability_zones.available.names, 0, 2)
  tags = {
    Proyecto = "AP7"
    Alumno   = var.alumno
  }
}

# Phase 1: network
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = local.cluster_name
  cidr = var.vpc_cidr
  azs  = local.azs

  public_subnets  = [for i in range(2) : cidrsubnet(var.vpc_cidr, 8, i)]
  private_subnets = [for i in range(2) : cidrsubnet(var.vpc_cidr, 4, i + 1)]

  enable_nat_gateway = true
  single_nat_gateway = true

  public_subnet_tags  = { "kubernetes.io/role/elb" = "1" }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = "1" }
}

# Phase 2: cluster and nodes
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = local.cluster_name
  kubernetes_version = var.kubernetes_version

  # Needed for kubectl from home and GitHub runners; access still requires IAM plus an access entry
  endpoint_public_access                   = true
  enable_cluster_creator_admin_permissions = true
  enable_irsa                              = true

  # EKS already encrypts Secrets with an AWS-owned key; a dedicated KMS key would cost extra
  create_kms_key    = false
  encryption_config = null

  cloudwatch_log_group_retention_in_days = 7

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  addons = {
    vpc-cni                = { before_compute = true, most_recent = true }
    eks-pod-identity-agent = { before_compute = true, most_recent = true }
    kube-proxy             = { most_recent = true }
    coredns                = { most_recent = true }
    aws-ebs-csi-driver = {
      most_recent = true
      pod_identity_association = [{
        role_arn        = module.ebs_csi_identity.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
    }
    # Phase 9: Container Insights and container logs
    amazon-cloudwatch-observability = {
      most_recent = true
      # No APM injection: its init containers violate the "restricted" Pod Security level
      configuration_values = jsonencode({
        manager = { applicationSignals = { autoMonitor = { monitorAllServices = false } } }
      })
      pod_identity_association = [{
        role_arn        = module.cloudwatch_identity.iam_role_arn
        service_account = "cloudwatch-agent"
      }]
    }
  }

  eks_managed_node_groups = {
    default = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = [var.node_instance_type]
      min_size       = 1
      max_size       = 3
      desired_size   = var.node_desired_size
      subnet_ids     = module.vpc.private_subnets
    }
  }

  # The pipeline can only edit objects inside andes-prod
  access_entries = {
    github = {
      principal_arn = aws_iam_role.github.arn
      policy_associations = {
        deploy = {
          policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
          access_scope = { type = "namespace", namespaces = ["andes-prod"] }
        }
      }
    }
  }
}

# One least-privilege role per controller, bound through EKS Pod Identity
module "ebs_csi_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name                      = "${local.cluster_name}-ebs-csi"
  attach_aws_ebs_csi_policy = true
}

module "cloudwatch_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name                                       = "${local.cluster_name}-cw"
  attach_aws_cloudwatch_observability_policy = true
}

module "lbc_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name                            = "${local.cluster_name}-lbc"
  attach_aws_lb_controller_policy = true
  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
    }
  }
}

# Phase 3: Helm add-ons
resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server"
  chart      = "metrics-server"
  version    = var.metrics_server_chart_version
  depends_on = [module.eks]
}

resource "helm_release" "lbc" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = var.lbc_chart_version
  values = [yamlencode({
    clusterName    = module.eks.cluster_name
    region         = var.region
    vpcId          = module.vpc.vpc_id
    replicaCount   = 1
    serviceAccount = { create = true, name = "aws-load-balancer-controller" }
    defaultTags    = local.tags
  })]
  # The VPC must outlive the controller so it can clean up its load balancers
  depends_on = [module.eks, module.vpc, module.lbc_identity]
}

# Phase 4: image repositories
resource "aws_ecr_repository" "app" {
  for_each             = toset(["andes-api", "andes-frontend"])
  name                 = each.key
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
}

# Cost control
resource "aws_budgets_budget" "ap7" {
  name         = "ap7-10usd"
  budget_type  = "COST"
  limit_amount = "10"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # Credits would otherwise hide the spending
  cost_types { include_credit = false }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }
}
