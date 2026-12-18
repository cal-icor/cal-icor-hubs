# A second user pool, dedicated to workshops. Unlike the always-on user pool
# (which runs the regular student singleuser servers), this pool is normally
# scaled to zero and costs nothing. It is spun up only when a workshop is
# scheduled, then scaled back to zero afterward.
#
# This is the fallback pool in the workshop-nodes ComputeClass. The primary is
# ../workshop-pool-n4.
#
# Sizing (workshop = ~20-50 concurrent users, each 2G guarantee == limit, so no
# overcommit is possible and a full 100G of ALLOCATABLE memory is needed):
#   - machine_type n4d-highmem-16 (16 vCPU / 128G). After GKE system + daemonset
#     reservations a 128G node leaves ~116G allocatable, enough for all 50 users
#     at 2G on ONE node with headroom. A highmem-8 (64G) only fits ~28, which
#     would split a 50-person cohort across two nodes. The single bigger node
#     also wastes less to per-node overhead.
#   - initial_node_count 0 and min_nodes 0: the pool is created empty. Scale it
#     up (set max_nodes reached by the autoscaler as pods schedule, or bump
#     min_nodes for the duration of a workshop) only when a workshop runs.
#   - max_nodes 2: a safety valve for a 50+ turnout or a straggler pod that can't
#     fit the first node. The second node only spins up if the first is full.
#
# Two taints keep other pods off this pricey highmem node:
#   - hub.jupyter.org_dedicated=user, the SAME value as the regular user pool.
#     z2jh gives every singleuser pod a toleration for it
#     (scheduling.userPods.tolerations).
#   - cloud.google.com/compute-class=workshop-nodes. GKE adds the toleration to
#     pods that select the class.
# So routing a workshop here needs only a nodeSelector change
# (cloud.google.com/compute-class = workshop-nodes) in the hub's singleuser
# config, no extra toleration. The class is defined in
# support/templates/workshop-nodes-computeclass.yaml.
#
# Private nodes with Cloud NAT egress, like every other pool.
#
# State key derives from this path: "clusters/spring-2025/workshop-pool-n4d". Role-named, not
# date-stamped, so it stays stable across recreations; the date-stamped pool
# NAME lives in inputs below.
#
# Billing: resource_labels hub=workshop so this pool's node cost rolls up as a
# distinct line, separate from the shared student pool's hub=base.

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

  pool_name            = "workshop-pool-n4d-2026-12-21"
  enable_private_nodes = true

  # These nodes use no zonal PDs, so they can run in any zone. If one zone is
  # out of machines, the autoscaler tries another.
  node_locations = ["us-central1-a", "us-central1-b", "us-central1-c", "us-central1-f"]

  machine_type       = "n4d-highmem-16"
  initial_node_count = 0
  min_nodes          = 0
  max_nodes          = 2
  total_node_limits  = true # max_nodes caps the whole pool
  location_policy    = "ANY"
  disk_size_gb       = 200
  # N4 and N4D boot from Hyperdisk only.
  disk_type    = "hyperdisk-balanced"
  enable_gvnic = true

  # Both class pools share this pool-name, so the placeholder scaler counts
  # them as one pool.
  extra_node_labels = {
    "hub.jupyter.org/pool-name"      = "workshop-pool"
    "cloud.google.com/compute-class" = "workshop-nodes"
  }

  resource_labels = {
    hub                   = "workshop"
    "nodepool-deployment" = "workshop"
  }

  node_taints = [
    {
      key    = "hub.jupyter.org_dedicated"
      value  = "user"
      effect = "NO_SCHEDULE"
    },
    {
      key    = "cloud.google.com/compute-class"
      value  = "workshop-nodes"
      effect = "NO_SCHEDULE"
    },
  ]
}
