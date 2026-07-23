resource "kubernetes_namespace" "monitoring" {
  metadata {
    name = "monitoring"
  }

  depends_on = [module.eks]
}

# Pull the chart and apply CRDs directly so the pre-install hook Job never runs.
# On small nodes the hook Job pod can't be scheduled, causing a timeout.
resource "null_resource" "prometheus_crds" {
  triggers = {
    chart_version = var.prometheus_stack_chart_version
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -e
      helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update || true
      helm repo update prometheus-community
      TMPDIR=$(mktemp -d)
      helm pull prometheus-community/kube-prometheus-stack \
        --version "${var.prometheus_stack_chart_version}" \
        --untar --untardir "$TMPDIR"
      CRD_DIR="$TMPDIR/kube-prometheus-stack/charts/crds/crds"
      if [ -d "$CRD_DIR" ] && [ "$(ls -A $CRD_DIR)" ]; then
        kubectl apply --server-side --force-conflicts --request-timeout=300s -f "$CRD_DIR/"
      else
        helm template crd-install "$TMPDIR/kube-prometheus-stack" \
          --namespace monitoring --include-crds \
          | kubectl apply --server-side --force-conflicts --request-timeout=300s -f -
      fi
      rm -rf "$TMPDIR"
    EOT
  }

  depends_on = [kubernetes_namespace.monitoring]
}

resource "helm_release" "kube_prometheus_stack" {
  name       = "kube-prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = var.prometheus_stack_chart_version
  namespace  = kubernetes_namespace.monitoring.metadata[0].name

  wait             = false
  timeout          = 900
  create_namespace = false

  # CRDs already applied by null_resource above
  set {
    name  = "crds.enabled"
    value = "false"
  }

  # Disable admission webhook cert-patching Jobs — they run as pre-install hooks
  # and time out on resource-constrained nodes
  set {
    name  = "prometheusOperator.admissionWebhooks.enabled"
    value = "false"
  }

  set {
    name  = "prometheusOperator.admissionWebhooks.patch.enabled"
    value = "false"
  }

  set {
    name  = "prometheusOperator.tls.enabled"
    value = "false"
  }

  set {
    name  = "grafana.adminPassword"
    value = var.grafana_admin_password
  }

  set {
    name  = "grafana.service.type"
    value = "LoadBalancer"
  }

  set {
    name  = "prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues"
    value = "false"
  }

  set {
    name  = "prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues"
    value = "false"
  }

  set {
    name  = "prometheus.prometheusSpec.ruleSelectorNilUsesHelmValues"
    value = "false"
  }

  set {
    name  = "prometheus.prometheusSpec.retention"
    value = "15d"
  }

  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.accessModes[0]"
    value = "ReadWriteOnce"
  }

  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.resources.requests.storage"
    value = "20Gi"
  }

  values = [
    yamlencode({
      # Reduced resource requests to fit within 2x t3.small nodes
      prometheusOperator = {
        resources = {
          requests = { cpu = "50m",  memory = "64Mi"  }
          limits   = { cpu = "200m", memory = "256Mi" }
        }
      }
      prometheus = {
        prometheusSpec = {
          resources = {
            requests = { cpu = "100m", memory = "256Mi" }
            limits   = { cpu = "500m", memory = "512Mi" }
          }
        }
      }
      alertmanager = {
        alertmanagerSpec = {
          resources = {
            requests = { cpu = "10m",  memory = "32Mi"  }
            limits   = { cpu = "100m", memory = "128Mi" }
          }
        }
      }
      grafana = {
        resources = {
          requests = { cpu = "50m",  memory = "64Mi"  }
          limits   = { cpu = "200m", memory = "256Mi" }
        }
        dashboardProviders = {
          "dashboardproviders.yaml" = {
            apiVersion = 1
            providers = [{
              name            = "default"
              orgId           = 1
              folder          = ""
              type            = "file"
              disableDeletion = false
              editable        = true
              options         = { path = "/var/lib/grafana/dashboards/default" }
            }]
          }
        }
        dashboards = {
          default = {
            kubernetes-cluster = { gnetId = 7249, revision = 1, datasource = "Prometheus" }
            kubernetes-nodes   = { gnetId = 6417, revision = 1, datasource = "Prometheus" }
            kubernetes-pods    = { gnetId = 6336, revision = 1, datasource = "Prometheus" }
          }
        }
      }
      "kube-state-metrics" = {
        resources = {
          requests = { cpu = "10m",  memory = "32Mi"  }
          limits   = { cpu = "100m", memory = "128Mi" }
        }
      }
      "prometheus-node-exporter" = {
        resources = {
          requests = { cpu = "10m", memory = "32Mi" }
          limits   = { cpu = "100m", memory = "64Mi" }
        }
      }
    })
  ]

  depends_on = [module.eks, kubernetes_namespace.monitoring, null_resource.prometheus_crds, kubernetes_storage_class.gp3, null_resource.gp2_not_default]
}
