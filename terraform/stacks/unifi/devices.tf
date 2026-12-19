# Adopted UniFi devices. Terraform can't adopt a device, only take over one the
# controller already has, so each device is imported by MAC first (the import
# blocks below). Attributes left out keep the controller's values.

locals {
  switch_01_mac = "74:fa:29:94:26:3c" # USW Pro Max 24 PoE, 10.42.1.2

  # The key is the device's name in NetBox and the address in Terraform; name
  # is what the UniFi console shows, after where the AP hangs.
  aps = {
    ap-01 = { mac = "90:41:b2:02:5a:69", model = "U7 Lite", name = "Basement AP" }
    ap-02 = { mac = "cc:35:d9:d6:dd:bc", model = "U7 Pro XG", name = "Family Room AP" }
    ap-03 = { mac = "cc:35:d9:d8:2c:38", model = "U7 Pro XG", name = "Second Floor AP" }
  }

  # switch-01 ports that carry something other than the switch default, from
  # NetBox (module.globals.switch_ports, see config/netbox/README.md): each interface
  # with a UniFi port profile set, named after the device its cable reaches.
  # Ports not listed (Joe's Mac on 3, pve-02, ap-02, ap-03, the spares) keep
  # the default: native Management with every VLAN tagged. Only ports that
  # already had an override on the controller (7 and 8, and 14, set by hand
  # for the doorbell) were imported; the rest were created as new overrides.
  switch_01_ports = module.globals.switch_ports["switch-01"]

  port_profile_id = merge(
    { for k, p in unifi_port_profile.trunk : k => p.id },
    { for k, p in unifi_port_profile.access : k => p.id },
  )
}

# A profile typed in NetBox must be one this stack defines.
check "switch_port_profiles_exist" {
  assert {
    condition     = alltrue([for p in values(local.switch_01_ports) : contains(keys(local.port_profile_id), p.profile)])
    error_message = "NetBox sets a UniFi port profile this stack doesn't have (or whose network isn't enabled): ${join(", ", distinct([for p in values(local.switch_01_ports) : p.profile if !contains(keys(local.port_profile_id), p.profile)]))}"
  }
}

# ---- Access points ---------------------------------------------------------

import {
  for_each = local.aps
  to       = unifi_device.ap[each.key]
  id       = each.value.mac
}

resource "unifi_device" "ap" {
  for_each = local.aps
  mac      = each.value.mac
  name     = each.value.name

  # Band steering is per AP since UniFi Network 10. Off, because it pushes
  # dual-band IoT devices and the Wi-Fi cameras off 2.4 GHz, which breaks
  # pairing and costs range. cowshed has no 2.4 GHz, so it loses nothing.
  bandsteering_mode = "off"

  # Never adopt or forget a device from Terraform.
  allow_adoption    = false
  forget_on_destroy = false
}

# ---- switch-01 ports -------------------------------------------------------
# One resource per port, so a mistake on one port doesn't rewrite the others.
# Ports 1 (OPNsense) and 4 (pve-01, which runs the controller) keep Management
# untagged with either profile, so moving them doesn't cut off the gateway or
# the controller.

import {
  for_each = { for k, v in local.switch_01_ports : k => v if contains(["7", "8", "14"], k) }
  to       = unifi_device_port.switch_01[each.key]
  id       = "${local.switch_01_mac}/${each.key}"
}

resource "unifi_device_port" "switch_01" {
  for_each        = local.switch_01_ports
  device_mac      = local.switch_01_mac
  index           = tonumber(each.key)
  name            = each.value.name
  port_profile_id = local.port_profile_id[each.value.profile]

  # What the controller stores for these ports today; set so the plan doesn't
  # clear them.
  poe_mode           = "auto"
  setting_preference = "auto"
}
