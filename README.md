# Aionn Microservices Infrastructure

Terraform + k3s deployment repository for the Aionn microservices platform. This repo is code-only until applied manually; merging here does not apply Terraform or deploy AWS resources.

## Architecture

- Dedicated Virtual Private Cloud in `ap-southeast-1` with public + private subnets (no NAT Gateway).
- **k3s** single-node on Amazon Linux 2023 Amazon EC2, managed through AWS Systems Manager (no SSH), with bundled Traefik ingress.
- **Self-hosted OpenSearch** on a separate Amazon EC2 instance, reachable only from the k3s node.
- **Amazon Relational Database Service for PostgreSQL 16** — one instance with 11 databases and 11 least-privilege roles created by the in-cluster `postgres-init` Job.
- **Amazon ElastiCache for Redis** single node, reachable only from k3s.
- **Application Load Balancer + AWS Certificate Manager** (HTTP to HTTPS redirect) forwarding to k3s Traefik; gateway readiness probe via Ingress.
- **Amazon Elastic Container Registry** repositories under `aionn-microservices/<repo-name>` for the 12 cloud images (gateway, 10 domain services, UCP). `aionn-discovery` (Eureka) is local only.
- **Monitoring in k3s** (optional, enabled by default): Prometheus, Grafana, Loki, Jaeger.
- **Continuous deployment**: manual GitHub Actions workflows use GitHub OpenID Connect + AWS Systems Manager to build/push images and deploy to the k3s Amazon EC2 instance. No long-lived AWS keys; no automatic deploy on push.

## Cloud architecture (AWS)

Cloud runs **self-managed k3s on a single Amazon EC2 node** with AWS managed services around it (no Amazon Elastic Kubernetes Service, no high availability).

```mermaid
flowchart TB
    Internet["Clients"] --> ALB["Application Load Balancer +<br/>AWS Certificate Manager"]
    ALB --> K3S["AWS EC2 · k3s<br/>(Traefik, app pods, Kafka, monitoring)"]

    subgraph AWS["AWS"]
        ALB
        K3S
        OS["AWS EC2 · OpenSearch"]
        RDS[("AWS RDS")]
        Redis[("AWS ElastiCache for Redis")]
        ECR["AWS ECR"]
        SM["AWS Secrets Manager"]
        SSM["AWS Systems Manager"]
    end

    K3S --> RDS
    K3S --> Redis
    K3S --> OS
    K3S --> ECR
    K3S --> SM
    GHA["GitHub Actions"] -->|OpenID Connect + Systems Manager| SSM
    SSM --> K3S
    GHA -->|push image| ECR
```

- **AWS managed:** Application Load Balancer + AWS Certificate Manager, Amazon Relational Database Service for PostgreSQL, Amazon ElastiCache for Redis, Amazon Elastic Container Registry, AWS Secrets Manager, AWS Systems Manager, AWS Identity and Access Management (with GitHub OpenID Connect).
- **Self-hosted on the k3s node:** k3s + Traefik, Kafka, Prometheus, Grafana, Loki, Jaeger, Promtail.
- **Self-hosted on a separate Amazon EC2 instance:** OpenSearch.
- **Database isolation:** one Amazon Relational Database Service for PostgreSQL instance with 11 databases and roles (`aionn_<service>` / `aionn_<service>_app`); each service gets its own secret `aionn-db-<service>`.
- **Why not Amazon Elastic Kubernetes Service + 11 PostgreSQL instances:** staging is kept cheap; the AWS account is on the Free plan, which caps database instances at 7. Moving to Amazon Elastic Kubernetes Service later mostly changes the platform layer, not the app manifests.

### Cloud vs local

| Concern | Local (Docker Compose) | Cloud (k3s) |
| --- | --- | --- |
| Services | 12 app containers + `discovery` | 12 Deployments (no `discovery`) |
| Service discovery | Eureka | Kubernetes Service DNS (Eureka disabled) |
| PostgreSQL | 11 separate `postgres-<service>` containers | 1 Amazon Relational Database Service for PostgreSQL instance with 11 databases/roles |
| Database credentials | per-service user/password | per-service secret `aionn-db-<service>` |
| Redis / Kafka / OpenSearch | containers | Amazon ElastiCache / Kafka pod / OpenSearch on Amazon EC2 |
| Entry point | container ports | Application Load Balancer → Traefik → gateway |

## Kubernetes runtime (k3s)

The Terraform-managed k3s Amazon EC2 instance is the only Kubernetes node. k3s runs both control plane and worker components and bundles Traefik as the ingress controller.

```mermaid
flowchart TB
    Node["AWS EC2 k3s node"] --> Traefik["Traefik Ingress"]
    Traefik --> Gateway["Namespace aionn<br/>gateway pod"]
    Gateway --> Services["10 service pods<br/>UCP pod"]
    Services --> Kafka["Kafka pod"]
    Services -.-> Monitoring["Prometheus · Grafana<br/>Loki · Jaeger · Promtail"]
```

Manifest layout:

- `k8s/base/`: namespace `aionn`, 12 application Deployments and Services (`gateway`, 10 domain services, `ucp`), `ingress.yaml`, `kafka.yaml`, and the one-shot `jobs/postgres-init-job.yaml` / `jobs/kafka-init-job.yaml` Jobs.
- `k8s/monitoring/`: Prometheus, Grafana, Loki, Jaeger, Promtail DaemonSet, Grafana ingress, and Prometheus recording rules.
- `kustomization.yaml` in each folder lists the resources applied by `kubectl apply -k`.

Kubernetes objects used here:

| Object | Role in this repo |
| --- | --- |
| `Namespace` | Isolates all Aionn workloads in `aionn`. |
| `Deployment` | Desired state for each application: 1 replica and the container image; recreates pods if they fail and performs RollingUpdate when the image changes. |
| `Pod` | One running instance of a service (one main container `app`); the gateway is a normal pod in the same namespace. |
| `Service` | Stable in-cluster DNS/IP and load balancing to pods (for example `aionn-gateway:8080`, `aionn-ucp:8081`, `kafka:9092`). |
| `Ingress` | Traefik HTTP routing from outside into a Service; `api.tuantranpro.id.vn` -> `aionn-gateway:8080`, plus hostless `/actuator/health/readiness` for the Application Load Balancer health check. |
| `ConfigMap` | Non-secret configuration mounted as files: Prometheus config and alerts, recording rules, Promtail, Loki, Grafana provisioning. |
| `Secret` | `aionn-runtime` injected from AWS Secrets Manager via `envFrom`; per-service database credentials in `aionn-db-<service>`; `ecr-registry` used as `imagePullSecrets`. |
| `Job` | One-shot initialization: `postgres-init` creates the 11 databases and 11 least-privilege roles; `kafka-init` creates the 10 topics; removed after 1 hour (`ttlSecondsAfterFinished`). |
| `DaemonSet` | Promtail runs one pod per node to tail `/var/log/pods/aionn_*/app/*.log` and push logs to Loki. |
| Probes and resources | Startup/readiness/liveness probes call `/actuator/health*`; `requests`/`limits` plus `JAVA_TOOL_OPTIONS` cap CPU and JVM heaps on the shared node. |
| `Kustomization` | Groups the manifests for `kubectl apply -k k8s/base` and `kubectl apply -k k8s/monitoring`. |

Request path:

```text
Client -> Application Load Balancer (HTTPS 443, AWS Certificate Manager) -> k3s node :80 (Traefik) -> Ingress -> Service -> Pod
Pod -> Service DNS -> another Pod (e.g. gateway -> http://aionn-ucp:8081)
Pod -> AWS RDS / AWS ElastiCache / OpenSearch / Kafka outside or beside the cluster
```

Deploy path:

1. `Deploy Platform` uses AWS Systems Manager to download this repo onto the k3s node, replaces `__ECR_REGISTRY__`, creates Secrets (`aionn-runtime`, `aionn-db-admin`, `aionn-db-init`, `aionn-db-<service>`, `ecr-registry`) from AWS Secrets Manager / `SERVICE_DB_CREDENTIALS`, applies `k8s/base`, waits for the init Jobs, and optionally applies `k8s/monitoring`.
2. `Deploy Service` builds and pushes an image to Amazon Elastic Container Registry on GitHub Actions, then uses AWS Systems Manager to run `kubectl set image deployment/aionn-<service> ...` and `kubectl rollout status`.
3. Re-running `Deploy Platform` keeps already deployed image tags, so manifest updates do not reset services to `:bootstrap`.

### Kubernetes vs local Docker Compose

For the current single-node, one-replica staging setup, the runtime result is intentionally close to Docker Compose: each service has one container instance, service DNS works the same way (`aionn-ucp:8081`), and configuration arrives via env/secret files. Docker Compose is still used for local development.

The differences matter when operating or scaling: Deployments continuously reconcile desired state and recreate failed pods; probes control traffic and restarts; Services/Ingress load-balance across pods; rolling updates replace pods with new image tags; Jobs handle initialization; manifests can be applied to a multi-node cluster without changing application images. With one k3s node and `replicas: 1`, there is still no high availability, and the default `maxUnavailable: 1` / `maxSurge: 0` strategy means a rollout briefly replaces the only pod.

## Scaling replicas

All application Deployments currently declare `replicas: 1`. Before raising replicas, check node CPU/RAM (`requests`/`limits`), database connection limits (`DB_POOL_MAX_SIZE` x replicas), and dependencies below.

The Kubernetes API is not exposed to workstations. Run `kubectl` on the k3s node through AWS Systems Manager (Session Manager or RunCommand) with `KUBECONFIG=/etc/rancher/k3s/k3s.yaml`, the same way the deploy workflows do.

Scale through the manifest (preferred for persistence across `Deploy Platform`) by changing `replicas` in `k8s/base/<service>.yaml`, or for a temporary test:

```bash
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
kubectl -n aionn scale deployment/aionn-gateway --replicas=2
kubectl -n aionn rollout status deployment/aionn-gateway
```

| Component | Scale replicas? | Notes |
| --- | --- | --- |
| `aionn-gateway` | Yes | Stateless routing, CORS, JWT verification/relay; the Service load-balances across pods. For zero-downtime rollouts use at least 2 replicas and set RollingUpdate `maxUnavailable: 0`, `maxSurge: 1`. |
| 10 domain services | Yes, with checks | HTTP pods share the service database, Redis, and Kafka. Flyway runs on startup and connection pools multiply by replicas; Kafka consumer groups can use at most one consumer per partition (3 partitions per topic). Verify chat WebSocket/STOMP behavior and ShedLock-protected schedulers under multiple replicas. |
| `aionn-ucp` | Yes, with checks | Shares `aionn_ucp` PostgreSQL and Redis; gateway calls the `aionn-ucp` Service so multiple pods are load-balanced. Verify webhook delivery and scheduled cleanup behavior. |
| `aionn-discovery` | Not deployed | Eureka runs only in local Docker Compose; Kubernetes uses Service DNS and the gateway's Eureka client is disabled. |
| `kafka` | Keep 1 in staging | Uses `Recreate` with a single `ReadWriteOnce` PersistentVolumeClaim. Scaling brokers needs a StatefulSet, one PersistentVolumeClaim per broker, KRaft quorum/replication settings. |
| Prometheus | Keep 1 | `Recreate` with a local `hostPath` time-series database is single-writer. High availability requires remote write/Thanos or a Prometheus operator with shared storage. |
| Grafana, Loki, Jaeger | Possible, but staging keeps 1 | Need shared storage/backends and capacity planning; the current single node cannot provide high availability. |
| Promtail | Automatic | It is a DaemonSet: adding nodes adds one Promtail pod per node; do not set replicas. |
| Amazon Relational Database Service, Amazon ElastiCache, OpenSearch | Independent of k8s replicas | These are single-instance external services; scaling app pods does not scale them. Use larger instances, read replicas, or multi-AZ/cluster modes for real capacity and high availability. |

For real multi-instance production, the k3s single-node Terraform layout would also need additional k3s agent nodes (or Amazon Elastic Kubernetes Service), Application Load Balancer targets across nodes, and highly available database/cache/search services. Scaling replicas on the current single Amazon EC2 node only adds process-level concurrency and is limited by that node's memory and CPU.

## Prerequisites for manual apply

- AWS CLI profile `aionn` authenticated to account `020272288314` (region `ap-southeast-1`).
- Terraform >= 1.8 (repo validated with 1.15.8).
- Existing issued AWS Certificate Manager certificate for `api.tuantranpro.id.vn` (already in account), or override `certificate_arn` / set `null` for HTTP-only.
- Populate `terraform/staging.tfvars` locally (gitignored) from `terraform/staging.tfvars.example`; put provider/SMTP secrets in `secret_values` (copy from your existing modulith local tfvars, never commit it).
- Manual DNS CNAME: after `terraform apply`, point `api.tuantranpro.id.vn` CNAME to output `alb_dns_name` (no Route53 hosted zone is managed here).

## Apply (manual, not executed automatically)

```powershell
$env:AWS_PROFILE = "aionn"
cd D:\mix-of-ucp-ecommerce\aionn-infra\terraform
terraform init
terraform apply -var-file staging.tfvars
```

Record outputs (`alb_dns_name`, `api_cname_instruction`, `runtime_secret_arn`, `grafana_admin_password`).

> Cost note: Amazon EC2, Amazon Relational Database Service, Amazon ElastiCache, OpenSearch, and the Application Load Balancer run hourly once applied. Destroy when not testing:
> `terraform destroy -var-file staging.tfvars`
>
> ECR cleanup: the 12 `aionn-microservices/aionn-*` repositories hold images after deploys, so `terraform destroy` fails at the ECR repositories unless they are emptied/deleted first (for example `aws ecr delete-repository --repository-name <repo> --force` for each of the 12 repos); then re-run the destroy.

## Deploy manifests and services

After `terraform apply` (and k3s bootstrap finishes, usually 1-3 minutes):

1. GitHub Actions -> `aionn-infra` -> **Deploy Platform (k3s manifests)** -> Run workflow (main branch). This applies namespace, secrets, database init, Kafka init, base app manifests, and monitoring.
2. Deploy images (each is `workflow_dispatch`, builds from the service repo's `main` and rolls out the k3s deployment through AWS Systems Manager):

```powershell
$services = @("gateway","identity-service","catalog-service","inventory-service","ordering-service","payment-service","shipping-service","promotion-service","notification-service","recommendation-service","chat-service","ucp")
foreach ($s in $services) {
  gh workflow run deploy-service.yml --repo Aionn-Ecommerce-Platform/aionn-infra -f service=$s
}
```

Or run individual service workflows in Actions. Initial manifests use `:bootstrap` image tags; pods stay `ImagePullBackOff` until each service's deploy workflow pushes and sets its image.

3. Update the manual DNS CNAME for `api.tuantranpro.id.vn` -> Application Load Balancer DNS name from Terraform output.
4. Verify:
   - `https://api.tuantranpro.id.vn/actuator/health/readiness`
   - `https://api.tuantranpro.id.vn/.well-known/ucp`
   - `https://api.tuantranpro.id.vn/.well-known/oauth-authorization-server` and `https://api.tuantranpro.id.vn/.well-known/oauth-protected-resource`
   - `https://api.tuantranpro.id.vn/grafana/` (admin password = `GRAFANA_ADMIN_PASSWORD` in runtime secret / Terraform output)
   - Kafka topics and databases via `kubectl -n aionn get pods,jobs,pvc`

## Notes / limits

- Single-node k3s and single-node OpenSearch, PostgreSQL, Redis are for staging/demo, not high-availability production.
- Initial runtime databases are empty; Flyway runs schema migrations only. Demo seed SQL is not auto-applied in AWS.
- UCP identity-linking settings are wired in `k8s/base/ucp.yaml`: `UCP_BUYER_JWT_SECRET` / `UCP_BUYER_JWT_ISSUER` are mapped from the `aionn-runtime` keys `IDENTITY_JWT_SECRET` / `IDENTITY_JWT_ISSUER` (same values the gateway verifies, so UCP validates storefront buyer JWTs locally), and `UCP_OAUTH_CLIENTS` is set inline to the demo public client `demo-ai-assistant` with loopback redirect. The runtime secret also contains a `UCP_OAUTH_CLIENTS` entry, but the pod manifest's inline value overrides `envFrom`; update `k8s/base/ucp.yaml` to change pre-registered clients. Dynamic OAuth clients register through `POST /ucp/oauth2/register` and are stored in the `ucp_oauth_clients` table of `aionn_ucp`, so adding one needs no env change or redeploy.
- Image pull secret `ecr-registry` is refreshed by deploy workflows. If the node is restarted and a new image needs pulling after the Amazon Elastic Container Registry token expires, re-run the service deploy workflow or platform workflow.
- Monitoring: Promtail DaemonSet ships k3s pod logs to Loki (labels `compose_project="aionn"`, `container=<deployment>`, `namespace`, `pod`, `level`), and Prometheus recording rules pre-aggregate HTTP latency histograms for the Grafana p95 panels. Prometheus time-series data is stored on the node at `/var/lib/aionn-prometheus` with a single-writer `Recreate` rollout. Local compose still uses its own Promtail log shipping. Application metrics/traces and Grafana dashboards work via Prometheus/Jaeger.
