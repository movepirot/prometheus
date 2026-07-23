# EKS + ArgoCD + Prometheus + Grafana

Terraform setup for an EKS cluster with ArgoCD GitOps and a full Prometheus/Grafana monitoring stack.

## Stack

| Component | Details |
|---|---|
| Cloud | AWS eu-west-2 |
| Kubernetes | EKS 1.30 |
| Nodes | 3x t3.small |
| GitOps | ArgoCD 7.3.11 — syncs from [movepirot/gitops](https://github.com/movepirot/gitops) |
| App | [movepirot/app](https://github.com/movepirot/app) — deployed to `dev`, `test`, `prod` namespaces |
| Monitoring | kube-prometheus-stack 61.3.2 (Prometheus + Grafana + AlertManager) |
| Storage | gp3 StorageClass via EBS CSI driver |

---

## Files

| File | Purpose |
|---|---|
| `versions.tf` | Provider requirements |
| `main.tf` | AWS, Helm, Kubernetes, kubectl providers + auto-configure kubectl |
| `variables.tf` | Input variables |
| `terraform.tfvars` | Values (region, instance type, passwords) |
| `vpc.tf` | VPC, public/private subnets across 3 AZs, single NAT gateway |
| `eks.tf` | EKS cluster + managed node group + EBS CSI driver addon |
| `irsa.tf` | IAM role for EBS CSI driver (IRSA) |
| `argocd.tf` | ArgoCD Helm install + ApplicationSet + finalizer cleanup on destroy |
| `monitoring.tf` | kube-prometheus-stack — Prometheus, Grafana, AlertManager |
| `storage.tf` | gp3 StorageClass + demote gp2 as default |
| `security_groups.tf` | Port 9090 ingress rule for OpenLens API proxy |
| `outputs.tf` | URLs and helper commands |
| `eksctl/cluster.yaml` | Alternative cluster config using eksctl |

---

## Deploy

```bash
terraform init
terraform apply   # ~15-20 min
```

No manual steps required after apply — kubectl is configured automatically.

---

## Access

### Grafana
```bash
kubectl get svc -n monitoring kube-prometheus-stack-grafana \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```
- Username: `admin`
- Password: `prom-operator`

### ArgoCD
```bash
# URL
kubectl get svc -n argocd argocd-server \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'

# Admin password
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d && echo
```

### Prometheus
```bash
kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090
# http://localhost:9090
```

---

## OpenLens Metrics

In **Cluster Settings → Metrics**:

| Field | Value |
|---|---|
| Prometheus | `Prometheus Operator` |
| Prometheus Service Address | `monitoring/kube-prometheus-stack-prometheus:9090` |

---

## Destroy

```bash
terraform destroy
```

ArgoCD Application finalizers are stripped automatically before namespace deletion.

---

## Key Issues Solved

### EBS CSI Driver
EKS 1.23+ removed the in-tree EBS provisioner. Without the CSI driver, PersistentVolumeClaims stay `Pending` indefinitely. Added `aws-ebs-csi-driver` addon with an IRSA role.

### gp3 StorageClass
EKS creates a `gp2` StorageClass by default using the old in-tree provisioner. Replaced with a `gp3` StorageClass backed by the EBS CSI driver and demoted `gp2` to non-default.

### CRD Pre-install Hook Timeout
kube-prometheus-stack installs CRDs via pre-install hook Jobs. On small nodes these Jobs can't be scheduled, causing Helm to time out. Fixed by pre-installing CRDs via `helm pull` + `kubectl apply` in a `null_resource` and disabling the CRD sub-chart (`crds.enabled=false`).

### Admission Webhook Hook Timeout
A second set of pre-install hooks manages TLS certificates for the validating webhook. Disabled with:
```
prometheusOperator.admissionWebhooks.enabled = false
prometheusOperator.tls.enabled               = false
```

### Auth Token Expiry
The static `aws_eks_cluster_auth` token expires after 15 minutes. Long applies (EKS + Helm) exceeded this, causing `context deadline exceeded`. Fixed by switching all providers to `exec`-based auth (`aws eks get-token`) which fetches a fresh token on every call.

### Reduced Resource Requests
All components (Prometheus, Grafana, AlertManager, ArgoCD) have reduced resource requests to fit within 3x t3.small nodes (2 vCPU / 2GB RAM each).
