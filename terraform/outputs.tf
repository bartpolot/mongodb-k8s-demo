output "cluster_name" {
  description = "GKE cluster name"
  value       = google_container_cluster.mck_cluster.name
}

output "cluster_endpoint" {
  description = "GKE control plane endpoint"
  value       = google_container_cluster.mck_cluster.endpoint
  sensitive   = true
}

output "zone" {
  description = "GKE cluster zone"
  value       = google_container_cluster.mck_cluster.location
}

output "node_count" {
  description = "Number of nodes in the primary node pool"
  value       = google_container_cluster.mck_cluster.node_pool[0].node_count
}

output "machine_type" {
  description = "Computed GCE custom machine type based on node_cpus and node_ram_gb"
  value       = local.machine_type
}

output "vpc_name" {
  description = "Name of the dedicated VPC network"
  value       = google_compute_network.mck_vpc.name
}

output "allowed_cidr" {
  description = "IPv4 CIDR block permitted to access the GKE control plane and LoadBalancer services"
  value       = var.allowed_cidr
}

output "nat_ip" {
  description = "Static external IP address used by Cloud NAT for outbound cluster traffic"
  value       = google_compute_address.mck_nat_ip.address
}

output "get_credentials_command" {
  description = "Command to configure kubectl credentials for the GKE cluster"
  value       = "gcloud container clusters get-credentials ${google_container_cluster.mck_cluster.name} --zone ${google_container_cluster.mck_cluster.location} --project ${var.project_id}"
}
