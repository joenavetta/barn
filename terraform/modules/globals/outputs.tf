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
  description = "Vault and item titles Terraform reads secrets from (naming: <service>.<subsystem>.<name>)"
  value = {
    vault = "Home Infrastructure"
    items = {
      proxmox_pve_01 = "terraform.proxmox.pve-01"
      proxmox_pve_02 = "terraform.proxmox.pve-02"
      cloudflare     = "terraform.cloudflare.default"
      unifi          = "terraform.unifi.default"
      opnsense       = "terraform.opnsense.default"
      tailscale      = "terraform.tailscale.default" # OAuth client: username = client ID, credential = secret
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

# Static addresses (DHCP reservations on OPNsense, or static in the guest).
output "hosts" {
  value = {
    opnsense   = "10.42.1.1"
    switch-01  = "10.42.1.2" # UniFi core switch (Dnsmasq reservation on OPNsense)
    unifi      = "10.42.1.5" # UniFi OS Server VM on pve-01, kept in Management next to the devices it adopts
    pve-01     = "10.42.1.21"
    pve-02     = "10.42.1.22"
    pve-01-amt = "10.42.1.31" # Intel AMT on pve-01's 2.5GbE i226-LM port, static in MEBx (shares the host's MAC)
    pve-02-amt = "10.42.1.32" # Intel AMT on pve-02's onboard I219-LM (eno1), static in MEBx (shares the host's MAC)
    synology   = "10.42.1.10" # DS420+, static in DSM. On Management until the Servers VLAN exists, then 10.42.30.10
    smtp       = "10.42.30.25"
    authentik  = "10.42.30.30"
    mealie     = "10.42.30.31" # Docker host
    immich     = "10.42.30.32"
    postgres   = "10.42.30.33"
    netbox     = "10.42.30.34"
    pbs        = "10.42.30.40"
    uptimekuma = "10.42.30.41"
    dns-01     = "10.42.30.53" # AdGuard + Unbound on pve-01
    dns-02     = "10.42.30.54" # AdGuard + Unbound on pve-02
    caddy      = "10.42.35.10" # reverse proxy, also tag:proxy on the tailnet
    joe-mac    = "10.42.20.10" # Joe's Mac on cowshed Wi-Fi (Trusted), an admin device
    joe-iphone = "10.42.20.11" # Joe's iPhone on cowshed Wi-Fi (Trusted), an admin device (Hikvision app to the cameras)
    homeassist = "10.42.40.10" # HA Yellow
    sensorpush = "10.42.40.11" # SensorPush gateway (wired)
    appletv    = "10.42.40.12" # Apple TV: HomeKit home hub + Thread border router, next to the accessories on IoT
    lutron     = "10.42.40.13" # Lutron Caseta Smart Bridge (wired, switch-01 port 6)
    printer    = "10.42.45.10" # printer (wired, switch-01 port 5) on Local: no internet. Wi-Fi off
    # Wired PoE cameras on Cameras (no internet). Last octet kept from the
    # Firewalla's 10.0.3.x.
    doorbell-camera  = "10.42.50.10" # Reolink doorbell (PoE), switch-01 port 14
    porch-camera     = "10.42.50.11" # Hikvision, switch-01 port 16
    garage-camera    = "10.42.50.17" # Reolink, switch-01 port 22
    driveway-camera  = "10.42.50.25" # Hikvision, switch-01 port 2
    back-deck-camera = "10.42.50.27" # Hikvision ECI-B14F2, switch-01 port 21
    # Wi-Fi cameras (Reolink, cowshed-cameras SSID)
    basement-workshop-camera = "10.42.50.30"
    screened-porch-camera    = "10.42.50.31"
    basement-utility-camera  = "10.42.50.32"
    water-main-camera        = "10.42.50.33"
    exit                     = "10.42.70.10" # Tailscale exit node LXC
  }
}

# MAC addresses of devices that get their address from DHCP. A host listed
# here gets a Dnsmasq reservation from stacks/opnsense; leave it "" until known.
output "macs" {
  value = {
    joe-mac    = "5c:e9:1e:98:ac:6a" # Wi-Fi; Private Wi-Fi Address must stay Off (or Fixed) for cowshed
    joe-iphone = "62:90:01:09:d7:5c" # private Wi-Fi address for cowshed; must stay Fixed (not Rotating), or Off
    homeassist = "d8:3a:dd:63:6d:03" # HA Yellow: Settings > System > Network, or the switch port in UniFi
    sensorpush = "20:c7:4f:04:32:78" # label on the gateway, or the switch port in UniFi
    appletv    = "c0:95:6d:4d:ed:55" # Wi-Fi Address (Settings > General > About); stays on cowshed-iot, not wired. Private Wi-Fi Address Off
    lutron     = "00:0f:e7:83:2a:e5" # label underneath the bridge
    printer    = "f8:b4:6a:10:e8:4f" # wired Ethernet MAC (Wi-Fi is b0:68:e6:30:3a:87, and off)
    # Cameras: MACs as the Firewalla saw them
    doorbell-camera          = "ec:71:db:01:40:ac"
    porch-camera             = "a0:ff:0c:c8:3d:e9"
    garage-camera            = "ec:71:db:c9:18:cf"
    driveway-camera          = "a0:ff:0c:da:11:26"
    back-deck-camera         = "3c:1b:f8:ee:0c:32"
    basement-workshop-camera = "d0:76:02:5c:9e:4f" # Wi-Fi
    screened-porch-camera    = "d0:76:02:5c:70:6b" # Wi-Fi
    basement-utility-camera  = "d0:76:02:5c:37:00" # Wi-Fi
    water-main-camera        = "d0:76:02:5c:69:79" # Wi-Fi
  }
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
