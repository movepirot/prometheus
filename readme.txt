## Install Prometheus & Grafana on EKS — Summary

### 1. Terraform files created
| File              | Purpose                                                              |
|-------------------|----------------------------------------------------------------------|
| versions.tf       | Provider requirements                                                |
| main.tf           | AWS, Helm, Kubernetes, kubectl providers + auto-configure kubectl    |
| variables.tf      | Input variables                                                      |
| terraform.tfvars  | Values (region, instance type, etc.)                                 |
| vpc.tf            | VPC, subnets, NAT gateway                                            |
| eks.tf            | EKS cluster + managed node group + EBS CSI driver addon              |
| irsa.tf           | IAM role for EBS CSI driver                                          |
| argocd.tf         | ArgoCD Helm install + ApplicationSet + finalizer cleanup on destroy  |
| monitoring.tf     | kube-prometheus-stack (Prometheus + Grafana + AlertManager)          |
| storage.tf        | gp3 StorageClass + remove gp2 as default                            |
| security_groups.tf| Port 9090 rule for OpenLens                                          |
| outputs.tf        | URLs and helper commands                                             |

---

### 2. Key fixes required beyond vanilla install

EBS CSI driver — EKS 1.23+ removed in-tree EBS provisioner, PVCs stay Pending without it:
  aws-ebs-csi-driver = {
    most_recent              = true
    service_account_role_arn = module.ebs_csi_irsa_role.iam_role_arn
  }

gp3 StorageClass — EKS default gp2 uses old provisioner, replaced with CSI-based gp3

CRD pre-install hooks — kube-prometheus-stack hooks time out on small nodes,
install CRDs manually first via null_resource + helm pull

Disable admission webhook hooks — second set of hooks that also cause timeouts:
  prometheusOperator.admissionWebhooks.enabled = false
  prometheusOperator.tls.enabled = false

Reduced resource requests — all components trimmed to fit 3x t3.small nodes

exec-based auth — static aws_eks_cluster_auth token expires after 15 min during
long applies, replaced with aws eks get-token exec plugin

---

### 3. Deploy

  terraform init
  terraform apply   # ~15-20 min

---

### 4. Access

  # Grafana (admin / prom-operator)
  kubectl get svc -n monitoring kube-prometheus-stack-grafana \
    -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'

  # Prometheus
  kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090
  # http://localhost:9090

---

### 5. OpenLens metrics

  Prometheus:      Prometheus Operator
  Service Address: monitoring/kube-prometheus-stack-prometheus:9090

---

### 6. Destroy

  terraform destroy   # ArgoCD finalizers stripped automatically
