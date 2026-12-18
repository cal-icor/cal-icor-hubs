# Private node pool for the student singleuser notebook servers (and the
# node-placeholder-scaler's warm-spare placeholders). It is the fallback pool in
# the user-nodes ComputeClass. Two taints keep other pods off:
# hub.jupyter.org_dedicated=user and cloud.google.com/compute-class=user-nodes,
# both NO_SCHEDULE. Scheduling is by the cloud.google.com/compute-class node
# label. The hub.jupyter.org/pool-name label is overridden below.
#
# State key derives from this path: "clusters/spring-2025/user-pool-n4d". Role-named, not
# date-stamped, so it stays stable across recreations; the date-stamped pool NAME
# lives in inputs below.
#
# The module defaults carry the shared config; inputs here are the user-specific
# values this unit sets explicitly:
#   - machine_type n4d-highmem-8 (students are memory-bound)
#   - disk_size_gb 200 (the other pools use 100)
#   - min_nodes 0 (scales to zero when idle; the placeholder-scaler keeps a node
#     warm in practice)
#   - location_policy ANY (the other pools use BALANCED)
#   - disk_type hyperdisk-balanced and enable_gvnic (N4 and N4D need both)
#   - extra_node_labels and node_taints for the ComputeClass
#   - resource_labels hub=base (billing rollup)
# No cpu_manager_policy and no node sysctls; max_pods_per_node stays the module
# default 110.

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

terraform {
  source = "../../../modules/nodepools"
}

locals {
  cluster = read_terragrunt_config(find_in_parent_folders("cluster.hcl")).locals
}

inputs = {
  cluster = local.cluster.cluster_name

  pool_name            = "user-pool-n4d-2026-12-21"
  enable_private_nodes = true

  # These nodes use no zonal PDs, so they can run in any zone. If one zone is
  # out of machines, the autoscaler tries another.
  # us-central1 has no -d.
  node_locations = ["us-central1-a", "us-central1-b", "us-central1-c", "us-central1-f"]

  machine_type      = "n4d-highmem-8"
  min_nodes         = 0
  max_nodes         = 10
  total_node_limits = true # max_nodes caps the whole pool
  location_policy   = "ANY"
  disk_size_gb      = 200
  # N4 and N4D boot from Hyperdisk only.
  disk_type          = "hyperdisk-balanced"
  enable_gvnic       = true
  initial_node_count = 0

  # Both class pools share this pool-name, so the placeholder scaler counts
  # them as one pool.
  extra_node_labels = {
    "hub.jupyter.org/pool-name"      = "user-pool"
    "cloud.google.com/compute-class" = "user-nodes"
  }

  resource_labels = {
    hub                   = "base"
    "nodepool-deployment" = "base"
  }

  node_taints = [
    {
      key    = "hub.jupyter.org_dedicated"
      value  = "user"
      effect = "NO_SCHEDULE"
    },
    {
      key    = "cloud.google.com/compute-class"
      value  = "user-nodes"
      effect = "NO_SCHEDULE"
    },
  ]
}
