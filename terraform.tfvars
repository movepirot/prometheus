cluster_name       = "gitops-cluster"
region             = "eu-west-2"
kubernetes_version = "1.30"

node_instance_type = "t3.small"
node_desired_size  = 3
node_min_size      = 1
node_max_size      = 3

grafana_admin_password = "prom-operator"

gitops_repo_url = "https://github.com/movepirot/gitops"
