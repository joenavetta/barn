# Planned guests include secondary DNS, Uptime Kuma and IDS. PBS placement is open.
locals {
  node              = "pve-02"
  disk_datastore    = "local-lvm"
  snippet_datastore = "local"
}

# Exercise the node API even when this stack has no guests.
# tflint-ignore: terraform_unused_declarations
data "proxmox_virtual_environment_node" "host" {
  node_name = local.node
}

# Read only for its postconditions.
# tflint-ignore: terraform_unused_declarations
data "proxmox_datastores" "host" {
  node_name = local.node

  lifecycle {
    postcondition {
      condition = anytrue([
        for store in self.datastores : store.id == local.disk_datastore &&
        store.active && store.enabled && contains(store.content_types, "images")
      ])
      error_message = "pve-02 needs active local-lvm storage for VM disks and cloud-init drives."
    }
    postcondition {
      condition = anytrue([
        for store in self.datastores : store.id == local.snippet_datastore &&
        store.active && store.enabled && contains(store.content_types, "snippets")
      ])
      error_message = "Enable snippets on pve-02's local storage. See the stack README."
    }
  }
}
