# Allow the EKS control plane (cluster SG) to reach pods on port 9090
# so OpenLens can proxy Prometheus metrics through the Kubernetes API
resource "aws_vpc_security_group_ingress_rule" "prometheus_from_control_plane" {
  security_group_id            = module.eks.node_security_group_id
  referenced_security_group_id = module.eks.cluster_security_group_id
  from_port                    = 9090
  to_port                      = 9090
  ip_protocol                  = "tcp"
  description                  = "Allow control plane to reach Prometheus for kubectl proxy"

  tags = {
    Cluster   = var.cluster_name
    ManagedBy = "terraform"
  }
}
