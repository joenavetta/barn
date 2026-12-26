# opnsense

VLAN devices, firewall aliases, inter-VLAN rules and Dnsmasq DHCP reservations
on OPNsense, which routes between all VLANs. Uses
[`browningluke/opnsense`](https://registry.terraform.io/providers/browningluke/opnsense/latest).
The VLAN table and firewall matrix live in the plan doc (Network design).

VLANs move over one at a time. `networks_enabled` lists the VLAN devices that
exist (IoT first), and rules apply only to interfaces listed in `interfaces`.
Management (`lan`) stays out of `interfaces` until the cutover, so OPNsense's
default "LAN to any" rule keeps admin access to every VLAN until then.

## Addressing

Every VLAN uses the same layout: .1 is the gateway, .2-.99 are static (the
`hosts` map in `modules/globals`, as Dnsmasq reservations or set on the
device), and .100-.199 is the DHCP range (`dhcp_ranges` in `modules/globals`).
A `check` in `dnsmasq.tf` warns on plan if a static host lands in the range.

The provider can't manage Dnsmasq DHCP ranges, so set them by hand under
Services > Dnsmasq DNS & DHCP > DHCP ranges. Management (LAN) is
10.42.1.100 to 10.42.1.199.

## First apply: IoT (VLAN 40)

1. Create an OPNsense API user (System > Access > Users, with an API key) and
   store the key and secret in 1Password as `opnsense.api.terraform`, an
   API Credential (username = key, credential = secret).
2. Check `trunk_parent` is the NIC switch-01 plugs into (Interfaces >
   Assignments shows which `igcN` is LAN). Fill in the MACs of the IoT devices
   in `modules/globals` `macs`.
3. `terraform init -backend-config=../../backend.hcl && terraform apply`.
   This creates `vlan0.40`, the aliases and the Dnsmasq reservations. No rules yet.
4. In the GUI (the API can't do these):
   - Interfaces > Assignments: add `vlan0.40`, then enable it as "IoT" with
     static IPv4 10.42.40.1/24.
   - Services > Dnsmasq DNS & DHCP > General: add IoT to Interfaces.
   - Dnsmasq > DHCP ranges: IoT, 10.42.40.100 to 10.42.40.199.
5. Put the identifier IoT got (`optN`) in `interfaces` (`iot = "optN"`) and
   apply again. That adds the IoT rules: DNS on the gateway, internet, and a
   logged block for everything else, including the other home networks.
6. Check that Firewall > Rules > IoT has the automatic DHCP allow rule. If it
   doesn't, devices on IoT won't get an address.

## Second apply: Trusted (VLAN 20), Guest (VLAN 60), Cameras (VLAN 50)

Do this before the UniFi stack, so the Home and Guest SSIDs have DHCP
when they come up.

1. `terraform apply`. `networks_enabled` now lists `trusted` and `guest`, so
   this creates `vlan0.20` and `vlan0.60`. No rules yet. Adding `cameras`
   afterwards creates `vlan0.50` the same way.
2. In the GUI:
   - Interfaces > Assignments: add `vlan0.20` as "Trusted" with static IPv4
     10.42.20.1/24, `vlan0.60` as "Guest" with 10.42.60.1/24, and `vlan0.50`
     as "Cameras" with 10.42.50.1/24. Enable them.
   - Services > Dnsmasq DNS & DHCP > General: add Trusted, Guest and Cameras
     to Interfaces.
   - Dnsmasq > DHCP ranges: Trusted 10.42.20.100 to 10.42.20.199, and Guest
     10.42.60.100 to 10.42.60.199 (a shorter lease, like 4h, suits guests),
     and Cameras 10.42.50.100 to 10.42.50.199.
   - Press **Apply** on the Dnsmasq page (or restart the service) after
     adding the interfaces and ranges. Until it reloads, Dnsmasq ignores DHCP
     requests on the new VLANs and clients end up with 169.254.x addresses.
3. Uncomment `trusted`, `guest` and `cameras` in `interfaces` with the identifiers they
   got (`optN`), and apply again. Check the plan only adds rules on those two
   interfaces:
   - Trusted: DNS on the gateway, the reverse proxy, IoT, internet, admin
     devices to Management/Servers/Cameras, then a logged block.
   - Guest: DNS on the gateway, internet, then a logged block. Guests can't
     reach any home network.
   - Cameras: NTP from the gateway, then a logged block. No DNS and no
     internet, so set each camera's NTP server to 10.42.50.1. The Synology
     reaches the cameras from its side.
4. Check that Firewall > Rules > Trusted, Guest and Cameras have the automatic DHCP
   allow rule.

`admin_devices` lists the Trusted devices that may reach Management, Servers
and Cameras, by host name (`joe-mac` and `joe-iphone`). Each needs a reservation. `joe-mac`
gets its address and Wi-Fi MAC from NetBox. `joe-iphone` isn't in NetBox, so its
address and MAC are in `extra_clients` in `main.tf`. Set Private Wi-Fi
Address to Off (or Fixed) for cowshed so the MAC doesn't change.

## mDNS repeater (Trusted <-> IoT)

The Apple TV is the HomeKit home hub and Thread border router, so it lives on
IoT with the accessories. Phones and Macs on Trusted find it, and anything
else on IoT that speaks Bonjour (AirPlay, HomeKit), through the
os-mdns-repeater plugin. The provider can't manage plugins, so this is GUI
only:

1. System > Firmware > Plugins: install `os-mdns-repeater`.
2. Services > MDNS Repeater: Enable, Interfaces = Trusted and IoT (only those
   two; Guest and Cameras stay dark), Save. Then **restart** the service
   (Services > MDNS Repeater, or the restart icon on the dashboard). It reads
   its interface list only at start, so an interface added later stays dark
   until a restart.
3. `terraform apply` adds "Trusted mDNS to repeater" and "IoT mDNS to
   repeater" (UDP 5353 to 224.0.0.251). Without them the logged block on each
   interface drops the queries before the repeater sees them.

The existing "Trusted to IoT" rule is stateful, so the Home app and AirPlay
work from Trusted while IoT still can't open anything into Trusted. If AirPlay
mirroring stalls, check Firewall > Log Files > Live View for blocks from the
Apple TV (10.42.40.12) to Trusted, and add a narrow rule only for what shows
up.

The repeater is IPv4 only. That's enough for AirPlay and HomeKit discovery.
Thread and Matter devices are IPv6, and IoT has no routed IPv6, so a phone on
Trusted reaches them through the Apple TV hub rather than directly. Day-to-day
control from Trusted (and away from home) goes through the hub. If pairing a
new Matter device fails at the last step, join the phone to cowshed-iot for
the pairing and switch back after. Home Assistant is on IoT too, so its Matter
server reaches Thread devices directly.

## Local (VLAN 45): the printer

Local is for devices Trusted uses that never need the internet, starting
with the wired printer (10.42.45.10, switch-01 port 5, Wi-Fi off). VLAN 60
was the first idea, but Guest already has it. Rules on Local: NTP from the
gateway and mDNS to the repeater, then a logged block, so no DNS and no
internet. Trusted reaches it with a stateful "Trusted to Local" rule, so
printing and the web UI work and the printer can't open anything back.
Scan-to-computer would need a narrow Local -> Trusted rule.

1. `terraform apply` here. This creates `vlan0.45`, the `net_local` alias,
   the printer's Dnsmasq reservation and the Trusted to Local rule.
2. In the GUI:
   - Interfaces > Assignments: add `vlan0.45` as "Local" with static IPv4
     10.42.45.1/24, and tick **Enable Interface**. A new assignment starts
     disabled, and a disabled interface drops all traffic silently (no
     DHCP, nothing in a packet capture).
   - Services > Dnsmasq DNS & DHCP > General: add Local to Interfaces.
   - Dnsmasq > DHCP ranges: Local, 10.42.45.100 to 10.42.45.199. Press Apply.
   - Services > MDNS Repeater: add Local to Interfaces (Trusted, IoT, Local),
     Save, then **restart** the service, so Macs and phones find the printer
     over AirPrint. Without the restart the printer works by IP but doesn't
     show up in Add Printer.
3. Uncomment `local` in `interfaces` with the identifier it got (`optN`) and
   apply again. The plan should only add "Local NTP from gateway", "Local
   mDNS to repeater" and the Local block rule.
4. Apply the unifi stack (Local network, "Access: local", port 5), then
   power-cycle the printer or replug its cable so it asks for a new address.
5. Check Firewall > Rules > Local has the automatic DHCP allow rule, and
   set the printer's NTP server to 10.42.45.1 if it has the setting.

## The firewall's name

`firewall.home.cowshed.cc` (and plain `firewall`) should always be the
Management address, 10.42.1.1. Dnsmasq has that as a host entry (`dnsmasq.tf`).

By default Unbound also registers the system hostname itself, with one A
record per interface (10.42.1.1, .20.1, .40.1, .45.1, .50.1, .60.1). Those
answers come from Unbound before the query is forwarded to Dnsmasq, so a
client gets all of them and picks one at random. Turn that off in the GUI:

- Services > Unbound DNS > General: untick **Register System Records**
  (older releases call it "Do not register system A/AAAA records": tick it).
  Save and Apply.

The provider's `opnsense_unbound_settings` could set this, but it is a
singleton that rewrites every Unbound setting to its defaults unless all of
them are copied into Terraform (`general.enabled` defaults to false), so it
stays a GUI setting for now.

Check from a Mac: `dscacheutil -flushcache; dig +short firewall.home.cowshed.cc`
should print only 10.42.1.1.

Not here yet: Kea, the
Tailscale plugin settings (GUI only), DHCP ranges (the provider can't manage
them), and importing the hand-made Dnsmasq hosts.
