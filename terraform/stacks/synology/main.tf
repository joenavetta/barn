# DSM on the DS420+ via synology-community/synology. The provider has no
# resources for shared folders, users, groups, permissions, storage, Hyper
# Backup tasks or Control Panel settings, so this stack covers only what it
# can manage safely: which packages are installed and running. See README.md.

# ---- Read-only checks ------------------------------------------------------

data "synology_core_network" "this" {}

output "network" {
  description = "DSM's network settings, as a check that the API login works"
  value = {
    server_name = data.synology_core_network.this.server_name
    gateway     = data.synology_core_network.this.gateway
    dns         = [data.synology_core_network.this.dns_primary, data.synology_core_network.this.dns_secondary]
  }
}

# ---- Packages --------------------------------------------------------------
# Imported on the first plan. Every attribute but `run` forces a replacement,
# and replacing a package uninstalls it, which can delete the data it owns
# (Surveillance Station recordings, Hyper Backup task settings). So Terraform
# only tracks "installed" and "running": the rest is ignored, Package Center
# keeps doing the updates, and prevent_destroy makes any plan that would
# remove a package fail instead.

import {
  for_each = var.packages
  to       = synology_core_package.this[each.key]
  id       = each.key
}

resource "synology_core_package" "this" {
  for_each = var.packages
  name     = each.key
  run      = each.value

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [beta, file, url, version, volume_path, wizard]
  }
}
