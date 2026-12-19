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
    discovery              = "aionn-discovery"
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

  databases = [
    "aionn_identity",
    "aionn_catalog",
    "aionn_inventory",
    "aionn_ordering",
    "aionn_payment",
    "aionn_shipping",
    "aionn_promotion",
    "aionn_notification",
    "aionn_recommendation",
    "aionn_chat",
    "aionn_ucp",
  ]
}
