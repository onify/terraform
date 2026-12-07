locals {
  # Preserve the StatefulSet identity of installations with a custom governing Service.
  gateway_service_name = "onify-citizen-gateway"
  gateway_name         = var.gateway_statefulset.service_name == local.gateway_service_name ? "${local.namespace}-gateway" : "${local.namespace}-hub-gateway"
  gateway_envs         = merge(try(local.profile.gateway_envs, {}), var.onify_gateway_envs, { PORT = "8686" })
}

resource "kubernetes_stateful_set_v1" "onify-gateway" {
  # Keep the existing [0] state address for installations already using the StatefulSet.
  count = 1

  metadata {
    name      = local.gateway_name
    namespace = local.workload_namespace
    labels = {
      app = local.gateway_name
    }
  }

  spec {
    service_name = var.gateway_statefulset.service_name
    replicas     = 1

    selector {
      match_labels = {
        app = local.gateway_name
      }
    }

    template {
      metadata {
        labels = {
          app = local.gateway_name
        }
      }

      spec {
        dynamic "image_pull_secrets" {
          for_each = distinct(concat(local.image_pull_secrets, var.gateway_statefulset.image_pull_secrets))
          content {
            name = image_pull_secrets.value
          }
        }

        container {
          name              = "hub-gateway"
          image             = var.onify_gateway_image
          image_pull_policy = coalesce(var.gateway_statefulset.image_pull_policy, var.image_pull_policy)

          readiness_probe {
            http_get {
              path = "/health/ready"
              port = 8686
            }
            period_seconds = 5
          }
          port {
            name           = "gateway"
            container_port = 8686
            protocol       = "TCP"
          }

          dynamic "env" {
            for_each = local.gateway_envs
            content {
              name  = env.key
              value = env.value
            }
          }
          dynamic "env_from" {
            for_each = var.runtime_secrets.gateway[*]
            content {
              secret_ref { name = env_from.value }
            }
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "onify-gateway" {
  depends_on = [kubernetes_stateful_set_v1.onify-gateway]

  lifecycle { create_before_destroy = true }

  metadata {
    name      = local.gateway_service_name
    namespace = kubernetes_namespace.customer_namespace.metadata[0].name
    labels = {
      app = local.gateway_name
    }
  }

  spec {
    selector = {
      app = local.gateway_name
    }
    type = "ClusterIP"

    port {
      name        = "gateway"
      port        = 8686
      target_port = "gateway"
      protocol    = "TCP"
    }
  }
}

output "gateway_service_selector" {
  description = "Pod selector for additional Services routing to this Gateway."
  value       = kubernetes_service_v1.onify-gateway.spec[0].selector
}
