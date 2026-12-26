# Adopted UniFi devices. Terraform can't adopt a device, only take over one the
# controller already has, so each device is imported by MAC first (the import
# blocks below). Attributes left out keep the controller's values.

locals {
  switch_01_mac = "74:fa:29:94:26:3c" # USW Pro Max 24 PoE, 10.42.1.2

  # The key is the device's name in NetBox and the address in Terraform; name
  # is what the UniFi console shows, after where the AP hangs.
  aps = {
    basement-ap     = { mac = "90:41:b2:02:5a:69", model = "U7 Lite", name = "Basement AP" }
    family-room-ap  = { mac = "cc:35:d9:d6:dd:bc", model = "U7 Pro XG", name = "Family Room AP" }
    second-floor-ap = { mac = "cc:35:d9:d8:2c:38", model = "U7 Pro XG", name = "Second Floor AP" }
  }

  # Preserve the existing resource addresses on switch-01. The temporary
  # stages use the same keys, so a port moving between VLANs updates in place.
  target      = jsondecode(file("${path.module}/../../../config/unifi/port-cutover.json"))
  exported_01 = tomap(module.globals.switch_ports["switch-01"])
  exported_02 = tomap(try(module.globals.switch_ports["switch-02"], {}))

  # Keep the original gateway (1), controller host (4) and switch-02 uplink
  # (17) usable while staging their destinations. Allow tagged guests on 23
  # until pve-01's bridge has moved to the X710.
  prepared_01 = merge(local.exported_01, {
    "13" = local.target["switch-01"]["13"]
    "15" = local.target["switch-01"]["15"]
    "21" = local.target["switch-01"]["21"]
    "23" = { name = "pve-01", profile = "Trunk: proxmox" }
    "25" = local.target["switch-01"]["25"]
  })
  prepared_02 = merge(local.exported_02, {
    "18" = local.target["switch-02"]["18"]
  })

  mapped_01 = var.port_map == "cutover" ? tomap(local.target["switch-01"]) : (
    var.port_map == "prepare" ? tomap(local.prepared_01) : local.exported_01
  )
  # Release the retired camera override on 16 before aggregating. Only the
  # temporary cutover map needs this overlay. The export must describe both
  # physical links before switching back to NetBox.
  switch_01_ports = var.port_map == "cutover" && var.synology_link != "single" ? merge(local.mapped_01, {
    "16" = local.mapped_01["15"]
  }) : local.mapped_01
  nas_ports_ready = try(
    var.port_map != "prepare" &&
    local.switch_01_ports["15"].name == "synology" &&
    local.switch_01_ports["15"].profile == "Access: management" &&
    local.switch_01_ports["16"] == local.switch_01_ports["15"] &&
    (var.port_map != "cutover" || local.mapped_01["16"] == { name = "reserved-nas", profile = "Disabled" }),
    false
  )
  switch_02_ports = var.port_map == "cutover" ? tomap(local.target["switch-02"]) : (
    var.port_map == "prepare" ? tomap(local.prepared_02) : local.exported_02
  )
  assigned_profiles = toset([
    for p in concat(values(local.switch_01_ports), values(local.switch_02_ports)) : p.profile
  ])

  port_profile_id = merge(
    { for k, p in unifi_port_profile.trunk : k => p.id },
    { for k, p in unifi_port_profile.access : k => p.id },
    # Disabled is a per-port setting. Clear any old profile assignment.
    { Disabled = null },
  )
}

# ---- Access points ---------------------------------------------------------

import {
  for_each = local.aps
  to       = unifi_device.ap[each.key]
  id       = each.value.mac
}

# Renamed after their locations in December 2026.
moved {
  from = unifi_device.ap["ap-01"]
  to   = unifi_device.ap["basement-ap"]
}

moved {
  from = unifi_device.ap["ap-02"]
  to   = unifi_device.ap["family-room-ap"]
}

moved {
  from = unifi_device.ap["ap-03"]
  to   = unifi_device.ap["second-floor-ap"]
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
# The adoption imports are for the three historical overrides only.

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

  # UniFi takes the complete LACP member list on the lead port only.
  op_mode           = var.synology_link == "lacp" && each.key == "15" ? "aggregate" : "switch"
  aggregate_members = var.synology_link == "lacp" && each.key == "15" ? [15, 16] : null

  # UniFi blocks all clients when port security has no allowed MACs.
  port_security    = each.value.profile == "Disabled" ? { enabled = true } : null
  tagged_vlan_mgmt = each.value.profile == "Disabled" ? "block_all" : null

  # Only the 24 copper ports support PoE. SFP+ ports must not set it.
  poe_mode           = tonumber(each.key) > 24 ? null : (each.value.profile == "Disabled" ? "off" : "auto")
  setting_preference = "auto"

  lifecycle {
    precondition {
      condition     = var.synology_link == "single" || local.nas_ports_ready
      error_message = "Synology staging requires the reserved cutover pair or matching Synology Management assignments on switch-01 ports 15 and 16."
    }
    precondition {
      condition     = contains(keys(local.port_profile_id), each.value.profile)
      error_message = "Unknown or unavailable UniFi profile on switch-01 port ${each.key}: ${each.value.profile}."
    }
    precondition {
      condition     = contains([for i in range(1, 27) : tostring(i)], each.key)
      error_message = "Invalid switch-01 port ${each.key}. Expected 1–26."
    }
  }
}

# ---- switch-02 ports (non-PoE) --------------------------------------------

resource "unifi_device_port" "switch_02" {
  for_each        = local.switch_02_ports
  device_mac      = module.globals.macs["switch-02"]
  index           = tonumber(each.key)
  name            = each.value.name
  port_profile_id = local.port_profile_id[each.value.profile]
  # UniFi blocks all clients when port security has no allowed MACs.
  port_security      = each.value.profile == "Disabled" ? { enabled = true } : null
  tagged_vlan_mgmt   = each.value.profile == "Disabled" ? "block_all" : null
  setting_preference = "auto"

  lifecycle {
    precondition {
      condition     = contains(keys(local.port_profile_id), each.value.profile)
      error_message = "Unknown or unavailable UniFi profile on switch-02 port ${each.key}: ${each.value.profile}."
    }
    precondition {
      condition     = contains([for i in range(1, 19) : tostring(i)], each.key)
      error_message = "Invalid switch-02 port ${each.key}. Expected 1–18."
    }
  }
}
