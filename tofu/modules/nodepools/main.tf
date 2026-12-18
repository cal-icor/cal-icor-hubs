# Reusable module for one private spring-2025 node pool: nodes get internal IPs
# only, and egress flows through the Cloud NAT in modules/network. Shared config
# lives in the module defaults; a caller sets only the pool-specific inputs
# (machine type, sizing, taints, labels).

resource "google_container_node_pool" "pool" {
  name    = var.pool_name
  cluster = var.cluster
  # A pool's location must equal its cluster's: the region for a regional
  # cluster, the zone for a zonal one. Falls back to var.region so the existing
  # spring-2025 regional pools, which pass no location, are unchanged.
  location = coalesce(var.location, var.region)

  # Zones the nodes run in. Pools with zonal PDs stay in the PD's zone; the user
  # and workshop pools span several.
  node_locations = var.node_locations

  # Matches how the existing pools were created (1 node per zone); the autoscaler
  # takes over from there.
  initial_node_count = var.initial_node_count

  # GKE rejects per-zone and total limits together, so the unused pair is null.
  autoscaling {
    min_node_count       = var.total_node_limits ? null : var.min_nodes
    max_node_count       = var.total_node_limits ? null : var.max_nodes
    total_min_node_count = var.total_node_limits ? var.min_nodes : null
    total_max_node_count = var.total_node_limits ? var.max_nodes : null
    location_policy      = var.location_policy
  }

  max_pods_per_node = var.max_pods_per_node

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  upgrade_settings {
    strategy        = "SURGE"
    max_surge       = 1
    max_unavailable = 0
  }

  # Per-pool: the cluster-level flag is off, so each pool opts into private nodes.
  network_config {
    enable_private_nodes = var.enable_private_nodes
  }

  node_config {
    machine_type = var.machine_type
    image_type   = var.image_type
    disk_type    = var.disk_type
    disk_size_gb = var.disk_size_gb

    service_account = var.node_service_account
    oauth_scopes    = var.oauth_scopes

    tags = var.node_tags

    # Kubernetes node labels. hub.jupyter.org/pool-name is the label helm
    # nodeSelectors pin, so it must equal the pool name; callers can merge in
    # anything else they need.
    labels = merge(
      { "hub.jupyter.org/pool-name" = var.pool_name },
      var.extra_node_labels,
    )

    # GCE instance labels: the billing/rollup dimension, keyed on hub.
    resource_labels = var.resource_labels

    metadata = {
      disable-legacy-endpoints = "true"
    }

    # N4 and N4D need gVNIC. Omitted when false, so existing pools don't change.
    dynamic "gvnic" {
      for_each = var.enable_gvnic ? [1] : []
      content {
        enabled = true
      }
    }

    shielded_instance_config {
      enable_integrity_monitoring = true
    }

    kubelet_config {
      # explicitly set this to ensure CPU CFS quota is enabled for the kubelet
      # and container runtime.
      cpu_cfs_quota                          = true
      insecure_kubelet_readonly_port_enabled = var.insecure_kubelet_readonly_port_enabled
      # Omitted when null (prometheus); "static" on the core pool for parity.
      cpu_manager_policy = var.cpu_manager_policy
    }

    # Kernel sysctl tuning. Emitted only when sysctls are passed (the core pool's
    # DH-3 TCP/IP tuning); omitted for pools that pass none, so they keep GKE
    # node defaults and stay a no-op.
    dynamic "linux_node_config" {
      for_each = length(var.linux_node_sysctls) > 0 ? [1] : []
      content {
        sysctls = var.linux_node_sysctls
      }
    }

    dynamic "taint" {
      for_each = var.node_taints
      content {
        key    = taint.value.key
        value  = taint.value.value
        effect = taint.value.effect
      }
    }
  }

  # GKE rewrites node_count as the autoscaler runs; ignore it so applies don't
  # fight the autoscaler.
  lifecycle {
    ignore_changes = [node_count]
  }
}
