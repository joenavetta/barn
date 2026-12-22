# DHCP reservations and DNS names in Dnsmasq. Unbound forwards home.cowshed.cc
# to Dnsmasq (10.42.1.1:53053), so these names resolve for every client.
#
# A host with a MAC gets a DHCP reservation; a host that sets its own static
# address (dnsmasq_dns_only) gets a DNS name only.
#
# Only the hosts listed here are managed for now. Entries made by hand in the
# GUI (switch-01, pve-01, pve-02, unifi) stay manual until they're imported.
# DHCP ranges are manual too: the provider can't manage them. Set every range
# to module.globals.dhcp_ranges (.100-.199); static hosts stay below .100.

locals {
  dnsmasq_managed = [
    "switch-02",
    "homeassist", "sensorpush", "joe-mac", "joe-iphone", "appletv", "lutron", "printer",
    # Cameras VLAN (wired)
    "front-door-camera", "back-porch-camera", "garage-camera", "driveway-camera", "back-deck-camera",
    "basement-workshop-camera", "screened-porch-camera", "basement-utility-camera", "water-main-camera",
  ]
  dnsmasq_dns_only = ["synology", "pve-01-amt", "pve-02-amt", "netbox"] # static in DSM / MEBx / cloud-init

  dnsmasq_hosts = merge(
    # Reserve only once the MAC is known (module.globals.macs).
    {
      for h in local.dnsmasq_managed : h => {
        ip   = local.hosts[h]
        macs = [module.globals.macs[h]]
      } if module.globals.macs[h] != ""
    },
    { for h in local.dnsmasq_dns_only : h => { ip = local.hosts[h], macs = [] } },
    # OPNsense itself, always on its Management address. Unbound must not
    # register its own system records (see README, "The firewall's name"),
    # or it answers "firewall" with every interface address instead.
    { firewall = { ip = local.hosts.opnsense, macs = [] } },
  )
}

# Keep the existing reservations when the NetBox DNS labels change.
moved {
  from = opnsense_dnsmasq_host.this["doorbell-camera"]
  to   = opnsense_dnsmasq_host.this["front-door-camera"]
}

moved {
  from = opnsense_dnsmasq_host.this["porch-camera"]
  to   = opnsense_dnsmasq_host.this["back-porch-camera"]
}

resource "opnsense_dnsmasq_host" "this" {
  for_each           = local.dnsmasq_hosts
  hostname           = each.key
  domain             = module.globals.internal_domain
  ip_addresses       = [each.value.ip]
  hardware_addresses = length(each.value.macs) > 0 ? each.value.macs : null
  description        = "Managed by barn (stacks/opnsense)"
}

# Static addresses must stay out of the DHCP range, or Dnsmasq can hand the
# same address to another client.
check "static_hosts_outside_dhcp" {
  assert {
    condition = alltrue([
      for h, ip in local.hosts : tonumber(split(".", ip)[3]) < 100
    ])
    error_message = "Static hosts must use .2-.99; .100-.199 is the DHCP range: ${join(", ", [for h, ip in local.hosts : "${h}=${ip}" if tonumber(split(".", ip)[3]) >= 100])}"
  }
}
