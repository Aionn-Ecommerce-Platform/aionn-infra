locals {
  name = "aionn-microservices-${var.environment}"

  common_tags = {
    Application = "aionn"
    Environment = var.environment
    ManagedBy   = "terraform"
    Stack       = "microservices-k3s"
  }

  public_subnet_cidrs  = [cidrsubnet(var.vpc_cidr, 8, 0), cidrsubnet(var.vpc_cidr, 8, 1)]
  private_subnet_cidrs = [cidrsubnet(var.vpc_cidr, 8, 10), cidrsubnet(var.vpc_cidr, 8, 11)]

  k3s_private_ip        = cidrhost(aws_subnet.public[0].cidr_block, 10)
  opensearch_private_ip = cidrhost(aws_subnet.public[0].cidr_block, 20)

  # Key => GitHub repository / image name. Images are stored under aionn-microservices/<repo-name>.
  build_repositories = {
    gateway                = "aionn-gateway"
    identity_service       = "aionn-identity-service"
    catalog_service        = "aionn-catalog-service"
    inventory_service      = "aionn-inventory-service"
    ordering_service       = "aionn-ordering-service"
    payment_service        = "aionn-payment-service"
    shipping_service       = "aionn-shipping-service"
    promotion_service      = "aionn-promotion-service"
    notification_service   = "aionn-notification-service"
    recommendation_service = "aionn-recommendation-service"
    chat_service           = "aionn-chat-service"
    ucp                    = "aionn-ucp"
  }

  # One PostgreSQL logical database and least-privilege application role per service.
  service_databases = {
    identity       = { database = "aionn_identity", role = "aionn_identity_app" }
    catalog        = { database = "aionn_catalog", role = "aionn_catalog_app" }
    inventory      = { database = "aionn_inventory", role = "aionn_inventory_app" }
    ordering       = { database = "aionn_ordering", role = "aionn_ordering_app" }
    payment        = { database = "aionn_payment", role = "aionn_payment_app" }
    shipping       = { database = "aionn_shipping", role = "aionn_shipping_app" }
    promotion      = { database = "aionn_promotion", role = "aionn_promotion_app" }
    notification   = { database = "aionn_notification", role = "aionn_notification_app" }
    recommendation = { database = "aionn_recommendation", role = "aionn_recommendation_app" }
    chat           = { database = "aionn_chat", role = "aionn_chat_app" }
    ucp            = { database = "aionn_ucp", role = "aionn_ucp_app" }
  }
}
