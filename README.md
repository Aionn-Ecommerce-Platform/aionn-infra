# Aionn Microservices Infrastructure

Terraform + k3s deployment repository for the Aionn microservices platform. This repo is code-only until applied manually; merging here does not apply Terraform or deploy AWS resources.

## Architecture

- Dedicated VPC `10.30.0.0/16` with 2 public + 2 private subnets in `ap-southeast-1` (no NAT Gateway; public EC2 nodes have public IPs for egress, private subnets host RDS/Redis).
- **k3s** single-node on Amazon Linux 2023 EC2 (`m7i-flex.large` default, 30 GiB gp3), managed over SSM (no SSH), with bundled Traefik ingress.
- **Self-hosted OpenSearch 2.18** single-node EC2 (`t3.small` default, 20 GiB gp3), Docker container on port 9200, reachable only from the k3s security group.
- **RDS PostgreSQL 16** (`db.t4g.micro` default) with multiple databases created by the in-cluster `postgres-init` Job.
- **ElastiCache Redis 7** (`cache.t4g.micro` default, single node, SG-restricted; no TLS/auth to match current service config).
- **ALB** (HTTPS with supplied ACM certificate, HTTP->HTTPS redirect) forwarding port 80 to k3s Traefik; gateway health probe uses a hostless Ingress path `/actuator/health/readiness`.
- **ECR** repositories under `aionn-microservices/<repo-name>` for all 13 images (gateway, discovery, 10 domain services, UCP).
- **Monitoring in k3s** (optional but enabled by default in platform deploy): Prometheus, Grafana at `/grafana/`, Loki, Jaeger; configuration is copied from the local monitoring setup in `aionn-microservices/infra/monitoring`.
- **Jenkins-free CD**: `aionn-infra` GitHub Actions manual workflows build/deploy services using GitHub OIDC and AWS SSM (`AWS-RunShellScript`) to the k3s EC2 instance. No long-lived AWS keys.
- **No automatic AWS deploy on push**: `deploy-platform.yml` and `deploy-service.yml` are `workflow_dispatch` only.

## Prerequisites for manual apply tomorrow

- AWS CLI profile `aionn` authenticated to account `020272288314` (region `ap-southeast-1`).
- Terraform >= 1.8 (repo validated with 1.15.8).
- Existing issued ACM cert for `api.tuantranpro.id.vn` (already in account), or override `certificate_arn` / set `null` for HTTP-only.
- Populate `terraform/staging.tfvars` locally (gitignored) from `terraform/staging.tfvars.example`; put provider/SMTP secrets in `secret_values` (copy from your existing modulith local tfvars, never commit it).
- Manual DNS CNAME: after `terraform apply`, point `api.tuantranpro.id.vn` CNAME to output `alb_dns_name` (no Route53 hosted zone is managed here).

## Apply (not executed by coding/CI)

```powershell
$env:AWS_PROFILE = "aionn"
cd D:\mix-of-ucp-ecommerce\aionn-infra\terraform
terraform init
terraform apply -var-file=staging.tfvars
```

Record outputs (`alb_dns_name`, `api_cname_instruction`, `runtime_secret_arn`, `grafana_admin_password`).

> Cost note: EC2/RDS/ElastiCache/OpenSearch/ALB run hourly once applied. Destroy when not testing:
> `terraform destroy -var-file=staging.tfvars`

## Deploy manifests and services

After `terraform apply` (and k3s bootstrap finishes, usually 1-3 minutes):

1. GitHub Actions -> `aionn-infra` -> **Deploy Platform (k3s manifests)** -> Run workflow (main branch). This applies namespace, secrets, RDS init, Kafka init, base app manifests, and monitoring.
2. Deploy images (each is `workflow_dispatch`, builds from the service repo's `main` and rolls out the k3s deployment via SSM):

```powershell
$services = @("discovery","gateway","identity-service","catalog-service","inventory-service","ordering-service","payment-service","shipping-service","promotion-service","notification-service","recommendation-service","chat-service","ucp")
foreach ($s in $services) {
  gh workflow run deploy-service.yml --repo Aionn-Ecommerce-Platform/aionn-infra -f service=$s
}
```

Or run individual service workflows in Actions. Initial manifests use `:bootstrap` image tags; pods stay `ImagePullBackOff` until each service's deploy workflow pushes and sets its image.

3. Update the manual DNS CNAME for `api.tuantranpro.id.vn` -> ALB DNS name from Terraform output.
4. Verify:
   - `https://api.tuantranpro.id.vn/actuator/health/readiness`
   - `https://api.tuantranpro.id.vn/.well-known/ucp`
   - `https://api.tuantranpro.id.vn/grafana/` (admin password = `GRAFANA_ADMIN_PASSWORD` in runtime secret / Terraform output)
   - Kafka topics and RDS databases via `kubectl -n aionn get pods,jobs,pvc`

## Notes / limits

- Single-node k3s and single-node OpenSearch/RDS/Redis are for staging/demo, not HA production.
- Initial runtime DBs are empty; Flyway runs schema migrations only. Demo seed SQL is not auto-applied in AWS.
- Image pull secret `ecr-registry` is refreshed by deploy workflows. If the node is restarted and a new image needs pulling after ECR token expiry, re-run the service deploy workflow or platform workflow.
- Monitoring: Promtail DaemonSet ships k3s pod logs to Loki (labels `compose_project="aionn"`, `container=<deployment>`, `namespace`, `pod`, `level`), and Prometheus recording rules pre-aggregate HTTP latency histograms for the Grafana p95 panels. Prometheus TSDB is stored on the node at `/var/lib/aionn-prometheus` with a single-writer `Recreate` rollout. Local compose still uses its own Promtail log shipping. Application metrics/traces and Grafana dashboards work via Prometheus/Jaeger.
