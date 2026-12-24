resource "random_password" "database" {
  length  = 32
  special = false
}

resource "random_password" "jwt_secret" {
  length  = 64
  special = false
}

resource "random_password" "mfa_key" {
  length  = 32
  special = false
}

resource "random_password" "internal_ucp_token" {
  length  = 40
  special = false
}

resource "random_password" "grafana_admin" {
  length  = 24
  special = false
}

resource "random_password" "service_db" {
  for_each = local.service_databases
  length   = 32
  special  = false
}

resource "aws_db_subnet_group" "main" {
  name       = local.name
  subnet_ids = aws_subnet.private[*].id
}

resource "aws_db_instance" "postgres" {
  identifier                      = "${local.name}-postgres"
  engine                          = "postgres"
  engine_version                  = "16"
  instance_class                  = var.db_instance_class
  allocated_storage               = var.db_allocated_storage
  storage_type                    = "gp3"
  storage_encrypted               = true
  db_name                         = "aionn"
  username                        = "aionn_app"
  password                        = random_password.database.result
  port                            = 5432
  db_subnet_group_name            = aws_db_subnet_group.main.name
  vpc_security_group_ids          = [aws_security_group.database.id]
  publicly_accessible             = false
  multi_az                        = false
  backup_retention_period         = var.db_backup_retention_days
  deletion_protection             = false
  skip_final_snapshot             = true
  auto_minor_version_upgrade      = true
  performance_insights_enabled    = false
  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]
}

resource "aws_elasticache_subnet_group" "main" {
  name       = local.name
  subnet_ids = aws_subnet.private[*].id
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id       = "${local.name}-redis"
  description                = "Aionn microservices ${var.environment} Redis"
  engine                     = "redis"
  node_type                  = var.redis_node_type
  port                       = 6379
  parameter_group_name       = "default.redis7"
  subnet_group_name          = aws_elasticache_subnet_group.main.name
  security_group_ids         = [aws_security_group.redis.id]
  at_rest_encryption_enabled = true
  automatic_failover_enabled = false
  multi_az_enabled           = false
  num_cache_clusters         = 1
  snapshot_retention_limit   = 0
  apply_immediately          = true
}

locals {
  ecr_registry = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"

  default_runtime_secrets = {
    POSTGRES_HOST         = aws_db_instance.postgres.address
    POSTGRES_PORT         = "5432"
    POSTGRES_LOCAL_PORT   = "5432"
    POSTGRES_USER         = aws_db_instance.postgres.username
    POSTGRES_PASSWORD     = random_password.database.result
    UCP_POSTGRES_HOST     = aws_db_instance.postgres.address
    UCP_POSTGRES_PORT     = "5432"
    UCP_POSTGRES_USER     = aws_db_instance.postgres.username
    UCP_POSTGRES_PASSWORD = random_password.database.result
    SERVICE_DB_CREDENTIALS = jsonencode({
      for name, cfg in local.service_databases : name => {
        user     = cfg.role
        password = random_password.service_db[name].result
      }
    })
    REDIS_HOST                           = aws_elasticache_replication_group.redis.primary_endpoint_address
    REDIS_PORT                           = "6379"
    REDIS_LOCAL_PORT                     = "6379"
    REDIS_PASSWORD                       = ""
    SPRING_KAFKA_BOOTSTRAP_SERVERS       = "kafka:9092"
    EUREKA_CLIENT_ENABLED                = "false"
    FLYWAY_ENABLED                       = "true"
    DB_POOL_MAX_SIZE                     = "4"
    DB_POOL_MIN_IDLE                     = "1"
    CATALOG_SEARCH_PROVIDER              = "opensearch"
    CATALOG_SEARCH_OPENSEARCH_HOST       = local.opensearch_private_ip
    CATALOG_SEARCH_OPENSEARCH_PORT       = "9200"
    CATALOG_SEARCH_OPENSEARCH_SCHEME     = "http"
    CATALOG_SEARCH_OPENSEARCH_INDEX_NAME = "catalog-products"
    OTEL_EXPORTER_OTLP_ENDPOINT          = "http://aionn-jaeger:4318"
    OTEL_TRACES_SAMPLER_PROBABILITY      = "1.0"
    LOGGING_STRUCTURED_FORMAT_CONSOLE    = "logstash"
    METRICS_SCRAPE_TOKEN                 = "local-metrics-token"
    UCP_METRICS_TOKEN                    = "local-metrics-token"
    SECURITY_CORS_ALLOWED_ORIGINS        = var.allowed_cors_origins
    CHAT_WS_ALLOWED_ORIGINS              = var.allowed_cors_origins
    GATEWAY_AUTH_ENABLED                 = "true"
    IDENTITY_JWT_ISSUER                  = "aionn-identity"
    IDENTITY_JWT_SECRET                  = random_password.jwt_secret.result
    GATEWAY_JWT_SECRET                   = random_password.jwt_secret.result
    IDENTITY_MFA_ENCRYPTION_KEY          = random_password.mfa_key.result
    INTERNAL_UCP_TOKEN                   = random_password.internal_ucp_token.result
    UCP_INTERNAL_TOKEN                   = random_password.internal_ucp_token.result
    COMMERCE_INTERNAL_TOKEN              = random_password.internal_ucp_token.result
    UCP_EVENT_URL                        = "http://aionn-ucp:8081/internal/ucp/events"
    UCP_PLATFORM_API_KEYS                = "staging-platform=staging-platform-secret"
    UCP_REQUIRE_HTTPS                    = "false"
    UCP_REDIS_DATABASE                   = "1"
    UCP_REST_ENDPOINT                    = "https://${var.api_domain}/ucp/v1"
    UCP_SERVING_STOREFRONT_BASE_URL      = var.frontend_base_url
    GRAFANA_ADMIN_PASSWORD               = random_password.grafana_admin.result
    # Safe non-production defaults so services pass startup validation even without external secrets.
    CAPTCHA_GOOGLE_SECRET_KEY        = "local-captcha-secret"
    IDENTITY_AUTH_GOOGLE_CLIENT_ID   = "local-google-client"
    IDENTITY_KYC_SHUFTI_CLIENT_ID    = "local-client"
    IDENTITY_KYC_SHUFTI_SECRET_KEY   = "local-secret"
    CLOUDINARY_CLOUD_NAME            = "local-cloud"
    CLOUDINARY_API_KEY               = "local-key"
    CLOUDINARY_API_SECRET            = "local-secret"
    GHN_BASE_URL                     = "https://dev-online-gateway.ghn.vn"
    GHN_API_TOKEN                    = ""
    TWILIO_ACCOUNT_SID               = "local-twilio-sid"
    TWILIO_AUTH_TOKEN                = "local-twilio-token"
    TWILIO_FROM_PHONE_NUMBER         = "+10000000000"
    IDENTITY_REGISTRATION_EXPOSE_OTP = "true"
  }

  runtime_secret_values = merge(local.default_runtime_secrets, var.secret_values, {
    # Derived values always win over copied/imported tfvars so they match this stack.
    POSTGRES_HOST         = aws_db_instance.postgres.address
    POSTGRES_LOCAL_PORT   = "5432"
    POSTGRES_USER         = aws_db_instance.postgres.username
    POSTGRES_PASSWORD     = random_password.database.result
    UCP_POSTGRES_HOST     = aws_db_instance.postgres.address
    UCP_POSTGRES_PORT     = "5432"
    UCP_POSTGRES_USER     = aws_db_instance.postgres.username
    UCP_POSTGRES_PASSWORD = random_password.database.result
    SERVICE_DB_CREDENTIALS = jsonencode({
      for name, cfg in local.service_databases : name => {
        user     = cfg.role
        password = random_password.service_db[name].result
      }
    })
    REDIS_HOST                      = aws_elasticache_replication_group.redis.primary_endpoint_address
    REDIS_PORT                      = "6379"
    REDIS_LOCAL_PORT                = "6379"
    REDIS_PASSWORD                  = ""
    FLYWAY_LOCATIONS                = "classpath:db"
    SPRING_FLYWAY_LOCATIONS         = "classpath:db"
    CATALOG_SEARCH_OPENSEARCH_HOST  = local.opensearch_private_ip
    OTEL_EXPORTER_OTLP_ENDPOINT     = "http://aionn-jaeger:4318"
    UCP_EVENT_URL                   = "http://aionn-ucp:8081/internal/ucp/events"
    UCP_REST_ENDPOINT               = "https://${var.api_domain}/ucp/v1"
    UCP_SERVING_STOREFRONT_BASE_URL = var.frontend_base_url
    SECURITY_CORS_ALLOWED_ORIGINS   = var.allowed_cors_origins
    CHAT_WS_ALLOWED_ORIGINS         = var.allowed_cors_origins
    GATEWAY_JWT_SECRET              = random_password.jwt_secret.result
    IDENTITY_JWT_SECRET             = random_password.jwt_secret.result
    INTERNAL_UCP_TOKEN              = random_password.internal_ucp_token.result
    UCP_INTERNAL_TOKEN              = random_password.internal_ucp_token.result
    COMMERCE_INTERNAL_TOKEN         = random_password.internal_ucp_token.result
    METRICS_SCRAPE_TOKEN            = "local-metrics-token"
    UCP_METRICS_TOKEN               = "local-metrics-token"
    GRAFANA_ADMIN_PASSWORD          = random_password.grafana_admin.result
    # UCP identity linking: the adapter verifies storefront buyer JWTs locally and runs the
    # OAuth 2.0 authorization server for the registered platform clients (public demo client).
    UCP_BUYER_JWT_SECRET = random_password.jwt_secret.result
    UCP_BUYER_JWT_ISSUER = "aionn-identity"
    UCP_OAUTH_CLIENTS = jsonencode([{
      client_id     = "demo-ai-assistant"
      client_name   = "Demo AI Assistant"
      platform_id   = "staging-platform"
      redirect_uris = ["http://127.0.0.1/callback"]
    }])
  })
}

resource "aws_secretsmanager_secret" "runtime" {
  name                    = "${local.name}/runtime"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "runtime" {
  secret_id     = aws_secretsmanager_secret.runtime.id
  secret_string = jsonencode(local.runtime_secret_values)
}

resource "aws_ssm_parameter" "k3s_instance_id" {
  name  = "/${local.name}/k3s-instance-id"
  type  = "String"
  value = aws_instance.k3s.id
}
