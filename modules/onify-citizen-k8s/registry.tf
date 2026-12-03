locals {
  image_pull_secrets = distinct(concat(kubernetes_secret.registry[*].metadata[0].name, var.image_pull_secrets))
}

resource "kubernetes_secret" "registry" {
  count = var.gcr_registry_keyfile == null ? 0 : 1

  metadata {
    name      = "onify-regcred"
    namespace = kubernetes_namespace.customer_namespace.metadata[0].name
  }

  type = "kubernetes.io/dockerconfigjson"
  data = {
    ".dockerconfigjson" = jsonencode({
      auths = {
        "eu.gcr.io" = {
          auth = base64encode("_json_key:${file(var.gcr_registry_keyfile)}")
        }
      }
    })
  }
}
