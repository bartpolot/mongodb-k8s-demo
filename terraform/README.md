# Terraform Infrastructure (GCP Only)

> **Cloud provider support:** This Terraform configuration currently supports **Google Cloud Platform (GCP / GKE) only**. Support for AWS (EKS) and Azure (AKS) is not implemented yet.

This directory provisions a network-protected Google Kubernetes Engine (GKE) cluster and its dedicated VPC infrastructure for running the MongoDB Controllers for Kubernetes (`mck/`) demo.

## What Gets Provisioned

- **Dedicated VPC & Subnet** (`google_compute_network`, `google_compute_subnetwork`): Custom-mode VPC (without GCP's permissive `default` SSH/RDP/ICMP rules) and a regional subnet with secondary IP ranges for pods and services.
- **Cloud Router & Cloud NAT** (`google_compute_router`, `google_compute_router_nat`, `google_compute_address`): Allows private worker nodes to initiate outbound connections (e.g., pulling container images and MongoDB binaries) without exposing node public IPs.
- **Network-Protected GKE Cluster & Node Pool** (`google_container_cluster`, `google_container_node_pool`): Zonal VPC-native GKE cluster with configurable custom worker node sizing (node count, vCPUs, RAM, and boot disk).
- **VPC Firewall Rules** (`google_compute_firewall`): Restricts external ingress strictly to the network configured in `terraform.tfvars` (plus Google Cloud Load Balancer health-check probers).

## Network Protection Model

All external entry points to the infrastructure are locked down to `allowed_cidr` (configured in `terraform.tfvars`):

1. **GKE Control Plane (`kubectl` / Kubernetes API)**:
   - Protected via `master_authorized_networks_config` with `gcp_public_cidrs_access_enabled = false` and `dns_endpoint_config.allow_external_traffic = false`.
   - Only clients originating from `allowed_cidr` can reach the Kubernetes API server.
2. **Worker Nodes**:
   - Provisioned with `enable_private_nodes = true`, so worker VMs have **no public IP addresses** and cannot be reached directly from the internet.
3. **Kubernetes `LoadBalancer` Services (e.g., Ops Manager UI, MongoDB external access)**:
   - `disable_l4_lb_firewall_reconciliation = true` prevents GKE from automatically creating `0.0.0.0/0` VPC firewall rules when `type: LoadBalancer` services are deployed.
   - Instead, Terraform manages the VPC firewall so external LoadBalancer IPs only accept traffic from `allowed_cidr` (and TCP health checks from Google Cloud's load balancer prober ranges).

## Prerequisites

1. **Terraform** `>= 1.3.0`
2. **Google Cloud SDK (`gcloud`)**, `kubectl`, and the GKE auth plugin:
   ```bash
   gcloud components install kubectl gke-gcloud-auth-plugin
   ```
3. **Authenticate with GCP**:
   ```bash
   gcloud auth login
   gcloud auth application-default login
   ```
4. **Enable required GCP APIs** on your target project:
   ```bash
   gcloud services enable container.googleapis.com compute.googleapis.com --project <YOUR_PROJECT_ID>
   ```

## Configuration

Copy the example variables file to `terraform.tfvars` (which is gitignored) and set `project_id` and `allowed_cidr` to your public IP (`/32`) or office/VPN subnet:

```bash
cp terraform.tfvars.example terraform.tfvars

# Find your current public IPv4 address:
echo "$(curl -s https://ifconfig.me)/32"
```

Example `terraform.tfvars`:

```hcl
project_id   = "my-gcp-project"
region       = "europe-west1"
zone         = "europe-west1-b"
cluster_name = "mck-demo"

# Only this CIDR can access the GKE API server and LoadBalancer services
allowed_cidr = "198.51.100.42/32"

# Worker node sizing
node_count     = 3
node_cpus      = 8
node_ram_gb    = 32
machine_series = "e2"
disk_size_gb   = 100
disk_type      = "pd-balanced"
```

### Variables Reference

| Variable | Required | Default | Description |
| --- | --- | --- | --- |
| `project_id` | Yes | — | GCP project ID where resources will be created. |
| `allowed_cidr` | Yes | — | IPv4 CIDR allowed to reach the GKE API and LoadBalancer services (cannot be `0.0.0.0/0`). |
| `region` | No | `europe-west1` | GCP region for the subnet, Cloud Router, and Cloud NAT. |
| `zone` | No | `europe-west1-b` | GCP zone for the zonal GKE cluster and worker nodes. |
| `cluster_name` | No | `mck-demo` | Prefix/name used for the GKE cluster and networking resources. |
| `node_count` | No | `3` | Number of worker nodes in the primary node pool. |
| `node_cpus` | No | `8` | vCPUs per worker node (even integer `>= 2`). |
| `node_ram_gb` | No | `32` | RAM in GiB per worker node (`>= 2`). |
| `machine_series` | No | `e2` | GCE machine series used to build the custom machine type (`e2`, `n2`, `n2d`, etc.). |
| `disk_size_gb` | No | `100` | Worker node boot disk size in GB. |
| `disk_type` | No | `pd-balanced` | Worker node boot disk type (`pd-standard`, `pd-balanced`, `pd-ssd`). |
| `subnet_cidr` | No | `10.10.0.0/24` | Primary IPv4 CIDR range for worker nodes. |
| `pods_cidr` | No | `10.48.0.0/14` | Secondary IPv4 CIDR range for GKE pods. |
| `services_cidr` | No | `10.52.0.0/20` | Secondary IPv4 CIDR range for GKE ClusterIP services. |

## Usage

1. **Initialize Terraform** (from the `terraform/` directory):
   ```bash
   cd terraform
   terraform init
   ```

2. **Preview the execution plan**:
   ```bash
   terraform plan
   ```

3. **Provision the infrastructure**:
   ```bash
   terraform apply
   ```

4. **Configure `kubectl` credentials** (must be run from a host within `allowed_cidr`):
   ```bash
   $(terraform output -raw get_credentials_command)
   kubectl get nodes
   ```

### Updating the Allowed Network

If your public IP changes (for example, when switching networks), update `allowed_cidr` in `terraform.tfvars` and run:

```bash
terraform apply
```

Updating `allowed_cidr` modifies GKE Master Authorized Networks and the VPC firewall rule **in place** in a few seconds without recreating the cluster.

> **Note when migrating an existing unprotected cluster:** Moving an existing cluster from the `default` network to the dedicated VPC with private nodes requires GKE cluster replacement (`ForceNew`). Back up any state you need before running `terraform apply` against an older deployment.

## Cleanup

To tear down the GKE cluster and all associated networking resources:

```bash
terraform destroy
```
