# Throwaway guests that prove the pinned templates work: one VM and one LXC on
# each node. This stack has its own state and declares only these four, so
# `terraform destroy` here can't reach a real guest. See README.md.

locals {
  templates = module.globals.proxmox_templates
  ssh_keys  = module.globals.ssh_public_keys

  # Fixed, high IDs so leftovers are easy to spot. Creation fails, rather than
  # replacing anything, if an ID is taken.
  vm_id  = 9901
  lxc_id = 9902

  description = "Template test (terraform/stacks/template-test). Safe to destroy"
  tags        = ["template-test"]
}

module "vm_pve_01" {
  source    = "../../modules/proxmox-vm"
  providers = { proxmox = proxmox.pve_01 }

  name                = "template-test-vm-01"
  description         = local.description
  node                = "pve-01"
  vm_id               = local.vm_id
  template_vm_id      = local.templates.vm_id
  vendor_data_file_id = local.templates.vendor_data_file_id
  cores               = 1
  memory_mb           = 1024
  disk_gb             = 8
  datastore           = local.templates.disk_datastores["pve-01"]
  bridge              = var.bridges["pve-01"]
  vlan_id             = var.vlan_id
  ssh_public_keys     = local.ssh_keys
  on_boot             = false
  tags                = local.tags
}

module "vm_pve_02" {
  source    = "../../modules/proxmox-vm"
  providers = { proxmox = proxmox.pve_02 }

  name                = "template-test-vm-02"
  description         = local.description
  node                = "pve-02"
  vm_id               = local.vm_id
  template_vm_id      = local.templates.vm_id
  vendor_data_file_id = local.templates.vendor_data_file_id
  cores               = 1
  memory_mb           = 1024
  disk_gb             = 8
  datastore           = local.templates.disk_datastores["pve-02"]
  bridge              = var.bridges["pve-02"]
  vlan_id             = var.vlan_id
  ssh_public_keys     = local.ssh_keys
  on_boot             = false
  tags                = local.tags
}

module "lxc_pve_01" {
  source    = "../../modules/proxmox-lxc"
  providers = { proxmox = proxmox.pve_01 }

  name             = "template-test-lxc-01"
  description      = local.description
  node             = "pve-01"
  vm_id            = local.lxc_id
  template_file_id = local.templates.lxc_file_id
  datastore        = local.templates.disk_datastores["pve-01"]
  bridge           = var.bridges["pve-01"]
  vlan_id          = var.vlan_id
  ssh_public_keys  = local.ssh_keys
  on_boot          = false
  tags             = local.tags
}

module "lxc_pve_02" {
  source    = "../../modules/proxmox-lxc"
  providers = { proxmox = proxmox.pve_02 }

  name             = "template-test-lxc-02"
  description      = local.description
  node             = "pve-02"
  vm_id            = local.lxc_id
  template_file_id = local.templates.lxc_file_id
  datastore        = local.templates.disk_datastores["pve-02"]
  bridge           = var.bridges["pve-02"]
  vlan_id          = var.vlan_id
  ssh_public_keys  = local.ssh_keys
  on_boot          = false
  tags             = local.tags
}

output "addresses" {
  description = "IPv4 addresses per guest. Log in as debian on the VMs and root on the containers"
  value = {
    template-test-vm-01  = module.vm_pve_01.ipv4_addresses
    template-test-vm-02  = module.vm_pve_02.ipv4_addresses
    template-test-lxc-01 = module.lxc_pve_01.ipv4_addresses
    template-test-lxc-02 = module.lxc_pve_02.ipv4_addresses
  }
}
