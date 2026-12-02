locals {
  node_ram_mb      = var.node_ram_gb * 1024
  machine_type     = "${var.machine_series}-custom-${var.node_cpus}-${local.node_ram_mb}"
  node_network_tag = "${var.cluster_name}-node"
}

resource "google_compute_network" "mck_vpc" {
  name                    = "${var.cluster_name}-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "mck_subnet" {
  name                     = "${var.cluster_name}-subnet"
  ip_cidr_range            = var.subnet_cidr
  region                   = var.region
  network                  = google_compute_network.mck_vpc.id
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }
}

resource "google_compute_address" "mck_nat_ip" {
  name   = "${var.cluster_name}-nat-ip"
  region = var.region
}

resource "google_compute_router" "mck_router" {
  name    = "${var.cluster_name}-router"
  region  = var.region
  network = google_compute_network.mck_vpc.id
}

resource "google_compute_router_nat" "mck_nat" {
  name                               = "${var.cluster_name}-nat"
  router                             = google_compute_router.mck_router.name
  region                             = var.region
  nat_ip_allocate_option             = "MANUAL_ONLY"
  nat_ips                            = [google_compute_address.mck_nat_ip.self_link]
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

resource "google_compute_firewall" "allow_internal" {
  name        = "${var.cluster_name}-allow-internal"
  network     = google_compute_network.mck_vpc.name
  description = "Allow internal communication across node, pod, and service CIDRs."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges = [
    var.subnet_cidr,
    var.pods_cidr,
    var.services_cidr,
  ]

  allow {
    protocol = "all"
  }
}

resource "google_compute_firewall" "allow_authorized_network" {
  name        = "${var.cluster_name}-allow-authorized-network"
  network     = google_compute_network.mck_vpc.name
  description = "Allow external ingress (including LoadBalancer services) only from the configured network."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges = [
    var.allowed_cidr,
    "${google_compute_address.mck_nat_ip.address}/32",
  ]
  target_tags = [local.node_network_tag]

  allow {
    protocol = "tcp"
  }

  allow {
    protocol = "udp"
  }

  allow {
    protocol = "icmp"
  }
}

resource "google_compute_firewall" "allow_lb_health_checks" {
  name        = "${var.cluster_name}-allow-lb-health-checks"
  network     = google_compute_network.mck_vpc.name
  description = "Allow Google Cloud Load Balancer health check probes to reach GKE nodes."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges = [
    "35.191.0.0/16",
    "130.211.0.0/22",
    "209.85.152.0/22",
    "209.85.204.0/22",
  ]
  target_tags = [local.node_network_tag]

  allow {
    protocol = "tcp"
  }
}

resource "google_container_cluster" "mck_cluster" {
  name     = var.cluster_name
  location = var.zone

  network    = google_compute_network.mck_vpc.id
  subnetwork = google_compute_subnetwork.mck_subnet.id

  deletion_protection = false

  # Prevent GKE from creating 0.0.0.0/0 firewall rules for LoadBalancer Services;
  # external ingress is strictly controlled by allow_authorized_network above.
  disable_l4_lb_firewall_reconciliation = true

  networking_mode = "VPC_NATIVE"
  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
  }

  control_plane_endpoints_config {
    dns_endpoint_config {
      allow_external_traffic = false
    }
  }

  master_authorized_networks_config {
    gcp_public_cidrs_access_enabled = false

    cidr_blocks {
      cidr_block   = var.allowed_cidr
      display_name = "Allowed network"
    }
  }

  node_pool {
    name       = "${var.cluster_name}-pool"
    node_count = var.node_count

    network_config {
      enable_private_nodes = true
    }

    node_config {
      machine_type = local.machine_type
      disk_size_gb = var.disk_size_gb
      disk_type    = var.disk_type

      tags = [local.node_network_tag]

      oauth_scopes = [
        "https://www.googleapis.com/auth/cloud-platform"
      ]

      labels = {
        workload = "mongodb-mck-demo"
      }
    }

    management {
      auto_repair  = true
      auto_upgrade = true
    }
  }

  depends_on = [
    google_compute_router_nat.mck_nat,
  ]
}

# Remove the PodDisruptionBudget before cluster teardown so GKE never deadlocks
# waiting to evict MongoDB pods during destroy.
resource "terraform_data" "cleanup_pdb_on_destroy" {
  input = {
    cluster_name = google_container_cluster.mck_cluster.name
    zone         = google_container_cluster.mck_cluster.location
    project_id   = var.project_id
  }

  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      gcloud container clusters get-credentials "${self.input.cluster_name}" \
        --zone "${self.input.zone}" \
        --project "${self.input.project_id}" >/dev/null 2>&1 && \
      kubectl delete pdb --all -n mongodb --ignore-not-found=true --timeout=30s || true
    EOT
  }
}
