# Guests on pve-01 (MS-03): application VMs/LXCs such as NetBox, Mealie, Immich.

locals {
  node = "pve-01"

  # Management is the untagged native network (UniFi "Default"), so no VLAN tag.
  mgmt     = module.globals.networks.mgmt
  unifi_ip = module.globals.hosts.unifi

  # Guest sizes come from NetBox (module.globals.vms); this stack owns only
  # what NetBox doesn't hold: template, cloud-init and network settings.
  vms = module.globals.vms
}

check "vms_on_this_node" {
  assert {
    condition     = alltrue([for name in ["unifi", "netbox"] : local.vms[name].node == local.node])
    error_message = "NetBox puts a guest this stack manages on another node: ${join(", ", [for name in ["unifi", "netbox"] : "${name}=${local.vms[name].node}" if local.vms[name].node != local.node])}"
  }
}

# --- UniFi OS Server --------------------------------------------------------
# Self-hosted UniFi console that runs UniFi Network (11+). It replaces the
# standalone UniFi Network Server, whose last release is 10.6. It runs its own
# Podman container, so it gets a VM (Ubiquiti's supported setup) instead of an
# LXC. It sits in Management next to the switch and APs it adopts.
#
# Cloud-init installs Podman and runs the installer on first boot. After that,
# UniFi OS updates itself from its own UI, so changing unifi_os_server_url later
# does not upgrade a running VM.

resource "proxmox_virtual_environment_file" "unifi_user_data" {
  content_type = "snippets"
  datastore_id = "local"
  node_name    = local.node

  source_raw {
    file_name = "unifi-user-data.yaml"
    data = templatefile("${path.module}/templates/unifi-user-data.yaml.tftpl", {
      hostname        = "unifi"
      fqdn            = "unifi.${module.globals.internal_domain}"
      ssh_public_keys = module.globals.ssh_public_keys
      installer_url   = var.unifi_os_server_url
      installer_sha   = var.unifi_os_server_sha256
    })
  }
}

module "unifi" {
  source      = "../../modules/proxmox-vm"
  name        = "unifi"
  description = "${local.vms.unifi.description}. Web UI https://unifi.${module.globals.internal_domain}:11443"
  node        = local.node

  template_vm_id = var.debian_template_vm_id

  # Ubiquiti's tier for up to 25 devices / 250 clients is 2 cores, 2 GB RAM
  # (+2 GB swap), 50 GB. The NetBox record doubles the RAM for headroom.
  cores     = local.vms.unifi.vcpus
  memory_mb = local.vms.unifi.memory_mb
  disk_gb   = local.vms.unifi.disk_gb

  ipv4_cidr    = "${local.unifi_ip}/${split("/", local.mgmt.cidr)[1]}"
  ipv4_gateway = local.mgmt.gateway
  dns_servers  = [local.mgmt.gateway]
  dns_domain   = module.globals.internal_domain

  user_data_file_id = proxmox_virtual_environment_file.unifi_user_data.id
  tags              = ["network", "unifi"]
}

output "unifi" {
  value = {
    vm_id  = module.unifi.vm_id
    web_ui = "https://${local.unifi_ip}:11443/"
    inform = "http://${local.unifi_ip}:8080/inform"
  }
}

# --- NetBox ---------------------------------------------------------------
# Inventory source of truth: devices, cabling, switch ports, IPs and VMs. Runs
# netbox-docker (NetBox, worker, Postgres, Valkey) on Docker. Cloud-init
# installs it on first boot and generates its database/Redis passwords and
# Django keys on the VM; they never pass through Terraform or 1Password.
# On Management for now, like the Synology; it moves to Servers with it.
# Upgrades are done on the VM (see README), so changing the versions below
# only matters for a rebuilt VM.

resource "proxmox_virtual_environment_file" "netbox_user_data" {
  content_type = "snippets"
  datastore_id = "local"
  node_name    = local.node

  source_raw {
    file_name = "netbox-user-data.yaml"
    data = templatefile("${path.module}/templates/netbox-user-data.yaml.tftpl", {
      hostname              = "netbox"
      fqdn                  = "netbox.${module.globals.internal_domain}"
      ssh_public_keys       = module.globals.ssh_public_keys
      netbox_docker_version = var.netbox_docker_version
      netbox_image_tag      = var.netbox_image_tag
      email_from            = "notifications@${module.globals.zone}"
    })
  }
}

module "netbox" {
  source      = "../../modules/proxmox-vm"
  name        = "netbox"
  description = "${local.vms.netbox.description}. Web UI http://netbox.${module.globals.internal_domain}/"
  node        = local.node

  template_vm_id = var.debian_template_vm_id

  cores     = local.vms.netbox.vcpus
  memory_mb = local.vms.netbox.memory_mb
  disk_gb   = local.vms.netbox.disk_gb

  ipv4_cidr    = "${module.globals.hosts.netbox}/${split("/", local.mgmt.cidr)[1]}"
  ipv4_gateway = local.mgmt.gateway
  dns_servers  = [local.mgmt.gateway]
  dns_domain   = module.globals.internal_domain

  user_data_file_id = proxmox_virtual_environment_file.netbox_user_data.id
  tags              = ["app", "netbox"]
}

output "netbox" {
  value = {
    vm_id  = module.netbox.vm_id
    web_ui = "http://netbox.${module.globals.internal_domain}/"
  }
}
