# Shared, non-secret values every stack reads with:
#   module "globals" { source = "../../modules/globals" }
# Change a value here once instead of in each stack.

output "zone" {
  description = "Public apex domain in Cloudflare"
  value       = "cowshed.cc"
}

output "internal_domain" {
  value = "home.cowshed.cc"
}

output "onepassword" {
  description = "Vault and item titles Terraform reads secrets from (naming: <system>.[<instance>.]<access>.<name>)"
  value = {
    vault = "barn"
    items = {
      proxmox_pve_01 = "proxmox.pve-01.api.terraform"
      proxmox_pve_02 = "proxmox.pve-02.api.terraform"
      cloudflare     = "cloudflare.api.terraform-dns"
      unifi          = "unifi.api.terraform"
      opnsense       = "opnsense.api.terraform"
      tailscale      = "tailscale.oauth.terraform" # OAuth client: username = client ID, credential = secret
      wifi_home      = "unifi.wifi.home"
      wifi_iot       = "unifi.wifi.iot"
      wifi_guest     = "unifi.wifi.guest"
      wifi_cameras   = "unifi.wifi.cameras"
    }
  }
}

output "proxmox_nodes" {
  value = {
    pve-01 = { endpoint = "https://pve-01.home.cowshed.cc:8006/" }
    pve-02 = { endpoint = "https://pve-02.home.cowshed.cc:8006/" }
  }
}

# Debian templates that bin/barn-pve-templates prepares on each node, pinned in
# config/proxmox/templates.json. Used when a guest is created; the guest
# modules ignore later changes, so a refresh doesn't replace anything.
locals {
  proxmox_templates = jsondecode(file("${path.module}/../../../config/proxmox/templates.json"))
}

output "proxmox_templates" {
  description = "Pinned Debian templates: VM template VMID, LXC template file ID, guest-agent vendor data and each node's disk datastore"
  value = {
    vm_id               = local.proxmox_templates.vm.vm_id
    lxc_file_id         = "local:vztmpl/${local.proxmox_templates.lxc.file}"
    vendor_data_file_id = "local:snippets/vendor-qemu-agent.yaml"
    disk_datastores     = { for name, n in local.proxmox_templates.nodes : name => n.disk_datastore }
  }
}

# Addressing, the same in every VLAN: .1 is the OPNsense gateway, .2-.99 are
# static (the hosts map below, as DHCP reservations or set on the device), and
# .100-.199 is the Dnsmasq DHCP range (dhcp_ranges). .200-.254 are spare.
output "dhcp_ranges" {
  description = "Dnsmasq DHCP range per network, from .100 to .199. Set by hand in OPNsense: the provider can't manage ranges"
  value = {
    for k, n in local.networks : k => {
      start = cidrhost(n.cidr, 100)
      end   = cidrhost(n.cidr, 199)
    }
  }
}

# One /24 per VLAN: 10.42.<vlan>.0/24, gateway .1 on OPNsense. Management is
# the untagged (native) network on every trunk, which UniFi calls "Default".
# 10.42.x is unusual enough not to collide with the 192.168.x / 10.0.x LANs
# admins connect from when they use the subnet router away from home.
locals {
  networks = {
    mgmt     = { vlan = 1, name = "Management", cidr = "10.42.1.0/24", gateway = "10.42.1.1", internet = true, native = true }
    trusted  = { vlan = 20, name = "Trusted", cidr = "10.42.20.0/24", gateway = "10.42.20.1", internet = true, native = false }
    servers  = { vlan = 30, name = "Servers", cidr = "10.42.30.0/24", gateway = "10.42.30.1", internet = true, native = false }
    proxy    = { vlan = 35, name = "Proxy", cidr = "10.42.35.0/24", gateway = "10.42.35.1", internet = true, native = false }
    iot      = { vlan = 40, name = "IoT", cidr = "10.42.40.0/24", gateway = "10.42.40.1", internet = true, native = false }
    local    = { vlan = 45, name = "Local", cidr = "10.42.45.0/24", gateway = "10.42.45.1", internet = false, native = false } # printers and other LAN-only devices
    cameras  = { vlan = 50, name = "Cameras", cidr = "10.42.50.0/24", gateway = "10.42.50.1", internet = false, native = false }
    guest    = { vlan = 60, name = "Guest", cidr = "10.42.60.0/24", gateway = "10.42.60.1", internet = true, native = false }
    exitnode = { vlan = 70, name = "Exit", cidr = "10.42.70.0/24", gateway = "10.42.70.1", internet = true, native = false }
  }
}

output "networks" {
  description = "VLANs: id, subnet, and whether the gateway lets them reach the internet"
  value       = local.networks
}

# Machines, VMs and switch ports come from NetBox, the source of truth, by way
# of inventory.json, which `barn-netbox export` writes. Change them in NetBox
# and export; don't edit inventory.json by hand. See config/netbox/README.md.
locals {
  inventory = jsondecode(file("${path.module}/inventory.json"))
}

# Static addresses (DHCP reservations on OPNsense, or static in the guest):
# NetBox IP addresses with a DNS name in internal_domain, keyed by its first
# label.
output "hosts" {
  value = { for name, h in local.inventory.hosts : name => h.ip }
}

# MAC addresses, "" when NetBox has none. A host in the opnsense stack's
# dnsmasq_managed list gets a Dnsmasq reservation once it has one.
output "macs" {
  value = { for name, h in local.inventory.hosts : name => h.mac }
}

# Proxmox guests, keyed by name: node, vcpus, memory_mb, disk_gb, description
# (NetBox virtual machines in the "pve" cluster).
output "vms" {
  value = local.inventory.vms
}

# Port profile per switch port, keyed by switch then port number (a string):
# { name, profile }. Only ports whose NetBox interface has a UniFi port profile
# are listed; the rest keep the switch default.
output "switch_ports" {
  value = local.inventory.switch_ports
}

# Apps family members reach through Caddy at <name>.home.cowshed.cc.
# backend/port are what Caddy proxies to (used for the Proxy -> Servers rule).
output "proxied_apps" {
  value = {
    mealie = { backend = "mealie", port = 9000 }
    immich = { backend = "immich", port = 2283 }
    auth   = { backend = "authentik", port = 9443 } # Authentik; must be reachable for OIDC logins
  }
}

output "ssh_public_keys" {
  value = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM/1d/NYgXuTGtxXHGEJNRViZWOc209+tLTqIuYu7q5G"]
}
