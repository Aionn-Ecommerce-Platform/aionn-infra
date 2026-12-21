output "alb_dns_name" {
  description = "Point the manual CNAME for api.tuantranpro.id.vn at this ALB DNS name."
  value       = aws_lb.application.dns_name
}

output "api_cname_instruction" {
  description = "Manual DNS/CNAME step (no Route53 hosted zone is managed by this stack)."
  value       = "CNAME ${var.api_domain} -> ${aws_lb.application.dns_name}"
}

output "api_base_url" {
  value = "${var.certificate_arn == null ? "http" : "https"}://${var.api_domain}"
}

output "grafana_url" {
  description = "Grafana is exposed through the ALB/Traefik at /grafana/."
  value       = "${var.certificate_arn == null ? "http" : "https"}://${var.api_domain}/grafana/"
}

output "k3s_instance_id" {
  value = aws_instance.k3s.id
}

output "k3s_instance_parameter" {
  description = "SSM parameter storing the k3s EC2 instance id for the deploy workflows."
  value       = aws_ssm_parameter.k3s_instance_id.name
}

output "k3s_private_ip" {
  value = aws_instance.k3s.private_ip
}

output "opensearch_private_ip" {
  value = aws_instance.opensearch.private_ip
}

output "rds_endpoints" {
  value = { for name, db in aws_db_instance.service : name => db.address }
}

output "redis_endpoint" {
  value = aws_elasticache_replication_group.redis.primary_endpoint_address
}

output "ecr_registry" {
  value = local.ecr_registry
}

output "ecr_repositories" {
  value = { for repo in aws_ecr_repository.images : repo.name => repo.repository_url }
}

output "runtime_secret_arn" {
  value = aws_secretsmanager_secret.runtime.arn
}

output "runtime_secret_name" {
  value = aws_secretsmanager_secret.runtime.name
}

output "grafana_admin_password" {
  description = "Initial Grafana admin password; stored in the runtime secret as GRAFANA_ADMIN_PASSWORD."
  value       = random_password.grafana_admin.result
  sensitive   = true
}

output "github_deploy_role_arn" {
  description = "Role assumed by aionn-infra deploy workflows via GitHub OIDC."
  value       = aws_iam_role.github_deploy.arn
}
