variable "aws_region" {
  description = "AWS region used by all resources."
  type        = string
  default     = "ap-southeast-1"
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
  default     = "staging"

  validation {
    condition     = contains(["development", "staging"], var.environment)
    error_message = "environment must be development or staging."
  }
}

variable "vpc_cidr" {
  description = "Dedicated VPC CIDR for the microservices staging stack. Keep it separate from the legacy modulith VPC."
  type        = string
  default     = "10.30.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr must be a valid IPv4 /16 CIDR."
  }
}

variable "api_domain" {
  description = "Public API hostname (manual CNAME points this at the ALB DNS name after apply)."
  type        = string
  default     = "api.tuantranpro.id.vn"
}

variable "frontend_base_url" {
  description = "Public storefront base URL used by UCP links/webhooks."
  type        = string
  default     = "https://tuantranpro.id.vn"
}

variable "allowed_cors_origins" {
  description = "Comma-separated browser origins accepted by the backend/gateway."
  type        = string
  default     = "https://tuantranpro.id.vn"
}

variable "certificate_arn" {
  description = "Existing issued ACM certificate ARN for api_domain. Leave null for HTTP-only staging."
  type        = string
  default     = "arn:aws:acm:ap-southeast-1:020272288314:certificate/06175483-f7e1-4e38-883e-2e988231eef2"
  nullable    = true
}

variable "k3s_instance_type" {
  description = "EC2 instance type for the single-node k3s cluster. m7i-flex.large (8 GiB) is the default Free Plan-friendly size; increase if available/needed."
  type        = string
  default     = "m7i-flex.large"
}

variable "k3s_root_volume_size" {
  description = "Root gp3 volume size in GiB for the k3s EC2 instance."
  type        = number
  default     = 30
}

variable "opensearch_instance_type" {
  description = "EC2 instance type for the single-node self-hosted OpenSearch catalog index."
  type        = string
  default     = "t3.small"
}

variable "opensearch_root_volume_size" {
  description = "Root gp3 volume size in GiB for the OpenSearch EC2 instance."
  type        = number
  default     = 20
}

variable "db_instance_class" {
  description = "RDS PostgreSQL instance class. db.t4g.micro keeps staging cheap; use db.t4g.small for heavier testing."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "Initial RDS gp3 storage in GiB."
  type        = number
  default     = 20
}

variable "db_backup_retention_days" {
  description = "RDS backup retention days (0 disables automated backups for cheap staging)."
  type        = number
  default     = 0
}

variable "redis_node_type" {
  description = "ElastiCache Redis node type."
  type        = string
  default     = "cache.t4g.micro"
}

variable "ecr_image_retention_count" {
  description = "Number of recent images kept per ECR repository."
  type        = number
  default     = 10
}

variable "github_org" {
  description = "GitHub organization owning aionn-infra and the service repositories."
  type        = string
  default     = "Aionn-Ecommerce-Platform"
}

variable "github_infra_repo" {
  description = "Infrastructure repository allowed to assume the GitHub OIDC deploy role."
  type        = string
  default     = "aionn-infra"
}

variable "secret_values" {
  description = "Additional runtime secrets (external providers, SMTP, etc.). Supply through a local gitignored tfvars file; never commit secrets."
  type        = map(string)
  sensitive   = true
  default     = {}
}
