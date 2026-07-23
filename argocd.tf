resource "kubernetes_namespace" "argocd" {
  metadata {
    name = "argocd"
  }

  depends_on = [module.eks]
}

# Strip ArgoCD Application finalizers before destroy so the argocd
# namespace is not left stuck in Terminating
resource "null_resource" "argocd_finalizer_cleanup" {
  triggers = {
    cluster_name = module.eks.cluster_name
  }

  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      for app in app-dev app-prod app-test; do
        kubectl patch application.argoproj.io/$app -n argocd \
          --type=json -p='[{"op":"remove","path":"/metadata/finalizers"}]' 2>/dev/null || true
      done
    EOT
  }

  depends_on = [helm_release.argocd]
}

resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version
  namespace  = kubernetes_namespace.argocd.metadata[0].name

  wait    = false
  timeout = 600

  set {
    name  = "server.service.type"
    value = "LoadBalancer"
  }

  set {
    name  = "configs.params.server\\.insecure"
    value = "true"
  }

  set {
    name  = "applicationSet.enabled"
    value = "true"
  }

  values = [
    yamlencode({
      # Reduced resource requests to fit on t3.small nodes
      server = {
        resources = {
          requests = { cpu = "50m",  memory = "64Mi"  }
          limits   = { cpu = "200m", memory = "256Mi" }
        }
      }
      repoServer = {
        resources = {
          requests = { cpu = "50m",  memory = "64Mi"  }
          limits   = { cpu = "200m", memory = "256Mi" }
        }
      }
      applicationSet = {
        resources = {
          requests = { cpu = "10m",  memory = "32Mi"  }
          limits   = { cpu = "100m", memory = "128Mi" }
        }
      }
      controller = {
        resources = {
          requests = { cpu = "100m", memory = "128Mi" }
          limits   = { cpu = "500m", memory = "512Mi" }
        }
      }
      dex = {
        resources = {
          requests = { cpu = "10m", memory = "32Mi"  }
          limits   = { cpu = "50m", memory = "128Mi" }
        }
      }
      redis = {
        resources = {
          requests = { cpu = "10m", memory = "32Mi" }
          limits   = { cpu = "100m", memory = "128Mi" }
        }
      }
      notifications = {
        resources = {
          requests = { cpu = "10m", memory = "32Mi" }
          limits   = { cpu = "100m", memory = "128Mi" }
        }
      }
    })
  ]

  depends_on = [kubernetes_namespace.argocd]
}

resource "kubectl_manifest" "argocd_applicationset" {
  yaml_body = <<-YAML
    apiVersion: argoproj.io/v1alpha1
    kind: ApplicationSet
    metadata:
      name: app-environments
      namespace: argocd
    spec:
      generators:
        - list:
            elements:
              - env: dev
                namespace: dev
                cluster: https://kubernetes.default.svc
              - env: test
                namespace: test
                cluster: https://kubernetes.default.svc
              - env: prod
                namespace: prod
                cluster: https://kubernetes.default.svc
      template:
        metadata:
          name: "app-{{env}}"
        spec:
          project: default
          source:
            repoURL: ${var.gitops_repo_url}
            targetRevision: main
            path: environments/{{env}}
          destination:
            server: "{{cluster}}"
            namespace: "{{namespace}}"
          syncPolicy:
            automated:
              prune: true
              selfHeal: true
            syncOptions:
              - CreateNamespace=true
  YAML

  depends_on = [helm_release.argocd]
}
