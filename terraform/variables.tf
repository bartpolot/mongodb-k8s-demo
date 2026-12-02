variable "project_id" {
  description = "The GCP project ID where the GKE cluster will be provisioned."
  type        = string
}

variable "region" {
  description = "The GCP region for resources."
  type        = string
  default     = "europe-west1"
}

variable "zone" {
  description = "The GCP zone for the zonal GKE cluster."
  type        = string
  default     = "europe-west1-b"
}

variable "cluster_name" {
  description = "Name of the GKE cluster."
  type        = string
  default     = "mck-demo"
}

variable "allowed_cidr" {
  description = "IPv4 CIDR block allowed to access the GKE control plane and cluster LoadBalancer services (e.g., 203.0.113.10/32 or 203.0.113.0/24)."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.allowed_cidr)) && var.allowed_cidr != "0.0.0.0/0"
    error_message = "allowed_cidr must be a valid IPv4 CIDR block (e.g., 203.0.113.10/32) and cannot be 0.0.0.0/0."
  }
}

variable "subnet_cidr" {
  description = "Primary IPv4 CIDR range for the GKE worker node subnet."
  type        = string
  default     = "10.10.0.0/24"

  validation {
    condition     = can(cidrnetmask(var.subnet_cidr))
    error_message = "subnet_cidr must be a valid IPv4 CIDR block."
  }
}

variable "pods_cidr" {
  description = "Secondary IPv4 CIDR range for GKE pods."
  type        = string
  default     = "10.48.0.0/14"

  validation {
    condition     = can(cidrnetmask(var.pods_cidr))
    error_message = "pods_cidr must be a valid IPv4 CIDR block."
  }
}

variable "services_cidr" {
  description = "Secondary IPv4 CIDR range for GKE ClusterIP services."
  type        = string
  default     = "10.52.0.0/20"

  validation {
    condition     = can(cidrnetmask(var.services_cidr))
    error_message = "services_cidr must be a valid IPv4 CIDR block."
  }
}

variable "node_count" {
  description = "Number of worker nodes in the GKE node pool."
  type        = number
  default     = 3

  validation {
    condition     = var.node_count >= 1
    error_message = "node_count must be at least 1."
  }
}

variable "node_cpus" {
  description = "Number of vCPUs per GKE worker node (must be an even number >= 2 for GCE custom machine types)."
  type        = number
  default     = 8

  validation {
    condition     = var.node_cpus >= 2 && var.node_cpus % 2 == 0
    error_message = "node_cpus must be an even number greater than or equal to 2."
  }
}

variable "node_ram_gb" {
  description = "Amount of RAM (in GiB) per GKE worker node."
  type        = number
  default     = 32

  validation {
    condition     = var.node_ram_gb >= 2
    error_message = "node_ram_gb must be at least 2."
  }
}

variable "machine_series" {
  description = "GCE machine series used to construct the custom machine type (e.g., e2, n2, n2d)."
  type        = string
  default     = "e2"
}

variable "disk_size_gb" {
  description = "Boot disk size in GB for each worker node."
  type        = number
  default     = 100
}

variable "disk_type" {
  description = "Boot disk type for each worker node (pd-standard, pd-balanced, pd-ssd)."
  type        = string
  default     = "pd-balanced"
}
