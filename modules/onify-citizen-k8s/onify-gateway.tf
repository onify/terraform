locals {
  gateway_stateful        = var.gateway_statefulset != null
  gateway_deployment_name = "${local.namespace}-gateway"
  gateway_name            = local.gateway_stateful ? "${local.namespace}-hub-gateway" : local.gateway_deployment_name
  gateway_envs            = merge(try(local.profile.gateway_envs, {}), var.onify_gateway_envs, { PORT = "8686" })
}

moved {
  from = kubernetes_deployment_v1.onify-gateway
  to   = kubernetes_deployment_v1.onify-gateway[0]
}

resource "kubernetes_deployment_v1" "onify-gateway" {
  count = try(var.gateway_statefulset.retain_deployment, true) ? 1 : 0

  metadata {
    name      = local.gateway_deployment_name
    namespace = local.workload_namespace
    labels = {
      app = local.gateway_deployment_name
    }
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = local.gateway_deployment_name
      }
    }

    template {
      metadata {
        labels = {
          app = local.gateway_deployment_name
        }
      }

      spec {
        dynamic "image_pull_secrets" {
          for_each = kubernetes_secret.registry
          content {
            name = image_pull_secrets.value.metadata[0].name
          }
        }

        container {
          name              = "gateway"
          image             = var.onify_gateway_image
          image_pull_policy = var.image_pull_policy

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

resource "kubernetes_stateful_set_v1" "onify-gateway" {
  count = local.gateway_stateful ? 1 : 0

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
          for_each = concat(kubernetes_secret.registry[*].metadata[0].name, var.gateway_statefulset.image_pull_secrets)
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
    name      = "onify-citizen-gateway"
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
