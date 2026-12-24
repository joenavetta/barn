# unifi

VLANs, port profiles, and SSIDs on the UniFi OS Server
(https://unifi.home.cowshed.cc:11443) via
[`ubiquiti-community/unifi`](https://registry.terraform.io/providers/ubiquiti-community/unifi/latest).
OPNsense is the gateway, so the networks are VLAN-only. Routing, DHCP and
firewall rules are in `stacks/opnsense`.

Networks move over one at a time: `networks_enabled` should match the same
variable in `stacks/opnsense`. Each SSID is created once its network is
enabled:

| SSID (`var.ssids`) | Network | Security | Bands | Notes |
|---|---|---|---|---|
| Home (`cowshed`) | Trusted, VLAN 20 | WPA3 only, PMF required | 5, 6 GHz | No 2.4 GHz; WPA2-only devices use IoT or Guest |
| IoT (`cowshed-iot`) | IoT, VLAN 40 | WPA2 | 2.4, 5 GHz | Enhanced IoT on, not isolated so HA can reach devices |
| Guest (`cowshed-guest`) | Guest, VLAN 60 | WPA2 | 2.4, 5 GHz | Client isolation; OPNsense allows only DNS and internet |
| Cameras (`cowshed-cameras`) | Cameras, VLAN 50 | WPA2 | 2.4, 5 GHz | Wi-Fi cameras; client isolation, no internet |

Passphrases are 1Password Password items `unifi.wifi.home`, `unifi.wifi.iot`,
`unifi.wifi.guest` and `unifi.wifi.cameras`.

Trunk profiles that carry every network are "Allow All". UniFi adds each new
network to the exclusions of every custom trunk, so a custom profile with an
empty exclusion list would silently stop carrying new VLANs.

## First apply: IoT (VLAN 40)

1. In the UniFi Network app, open **Integrations** (its own item in the left
   sidebar on UniFi OS Server, not under Settings) and create an API key.
   Store it in 1Password as `unifi.api.terraform`, an API Credential with
   the key in `credential`.
2. `terraform init -backend-config=../../backend.hcl && terraform apply`.
   This creates the VLAN-only "IoT" network (VLAN 40, DHCP guarding so only
   OPNsense answers) and the "Access: iot" and trunk port profiles.

For current port assignments, see [APs and switch ports](#aps-and-switch-ports).

## Second apply: Trusted, Guest and the SSIDs

Run the opnsense stack's "Second apply" first, so Trusted and Guest have
DHCP before anything joins them.

1. Create the passphrases. `--prompt` lets you type one that's easy to enter
   on a TV or a smart plug. Without it you get 32 random characters with
   symbols, which some IoT devices reject.

   ```
   barn-op new-item Password unifi.wifi.home  --target unifi --description "Home SSID (Trusted VLAN)" --prompt
   barn-op new-item Password unifi.wifi.iot   --target unifi --description "IoT SSID (IoT VLAN)" --prompt
   barn-op new-item Password unifi.wifi.guest --target unifi --description "Guest SSID (Guest VLAN)" --prompt
   barn-op new-item Password unifi.wifi.cameras --target unifi --description "Cameras SSID (Cameras VLAN)" --prompt
   ```

2. Pick the SSID names in `var.ssids` (or `terraform.tfvars`).
3. `terraform plan`. It should add the Trusted, Guest and Cameras networks,
   the "Access: trusted" and "Access: cameras" profiles and four SSIDs, and update the trunk profiles to
   carry the new VLANs. It must not replace the IoT network. If the AP group
   isn't called "All APs", the plan fails on `data.unifi_ap_group`; fix the
   name in `main.tf`.
4. `terraform apply`, then check Settings > Networks lists Trusted and Guest
   with their VLAN IDs. Ports and clients show the native VLAN as
   "40 (undefined)" and so on. That's cosmetic with a third-party gateway
   (IoT works with it too), so don't chase it. If a VLAN gets no DHCP,
   check that the switch's MAC table shows the client on the right VLAN,
   then look at OPNsense: the interface enabled, Dnsmasq, and a packet
   capture on port 67.
5. Join each SSID and check the address: cowshed 10.42.20.x, cowshed-iot
   10.42.40.x, cowshed-guest 10.42.60.x, cowshed-cameras 10.42.50.x. If they
   get 169.254.x, Dnsmasq on OPNsense needs an Apply (see stacks/opnsense).

## APs and switch ports

Terraform imports the three adopted APs and historical switch-01 overrides
on 7, 8 and 14. It names the APs Basement, Family Room and Second Floor
and turns band steering off. Normal runs (`port_map = "netbox"`) use the
committed NetBox export for both switches. No live NetBox access is needed.

Only ports with an assigned profile are managed. Removing a port resource
can leave its override in UniFi. Explicitly assign a replacement profile or
clear the override in UniFi and check it before reusing a port.

The NetBox choice `Disabled` clears the old profile, enables port security
with no allowed MAC addresses, blocks tagged VLANs and turns off PoE where
supported. UniFi then reports forwarding disabled and no native network.
Setting `forward = "disabled"` alone left forwarding enabled on this controller.

### Two-switch move

Both switches now use the NetBox export. The defaults are
`port_map = "netbox"` and `synology_link = "lacp"`. No local override
is required. Before planning from an older checkout, update to the
reconciled inventory and remove any stale `port_map` override.

The [cutover snapshot](../../../config/unifi/port-cutover.json) predates
the NAS bond. Its LACP overlay matches the 32 exported assignments at
handoff. Keep routine changes in NetBox. A reserved port can have a
profile and description without a connected cable.

The gateway is on 01/21. Ports 01/1 and 01/4 carry Cameras. Both Proxmox
management links are on switch-01. The controller runs on pve-01.

| Switch | Ports | Destination | Traffic |
|---|---|---|---|
| 01 | 1–5 | Front door, driveway, garage, back deck, back porch | Cameras 50, PoE |
| 01 | 6–10 | Rear doorbell, four cameras awaiting locations | Cameras 50, PoE |
| 01 | 13, 25 | pve-02, pve-01 X710-0 | Proxmox trunks |
| 01 | 15, 16 | Synology LAN 1 and LAN 2, LACP with lead port 15 | Management only |
| 01 | 23 | pve-01 Intel/AMT | Management only |
| 01 | 17–19 | Basement, family room, second floor APs | AP trunks, PoE |
| 01 | 21 | OPNsense LAN | All VLANs |
| 01 | 26 | switch-02 port 18 | All VLANs |
| 01 | 14, 20, 22 | Spare, future AP, IDS | Disabled, PoE off |
| 02 | 1–4 | Home Assistant, Lutron, SensorPush, Abode | IoT 40 |
| 02 | 9 | Printer | Local 45 |
| 02 | 13, 14 | Work and personal docks | Trusted 20 |
| 02 | 17 | pve-01 X710-1, reserved for failover | Proxmox trunk |
| 02 | 18 | switch-01 port 26 | All VLANs |

Trunks use native Management. APs carry 20, 40, 50 and 60. Proxmox
carries 40 now, plus 30, 35 and 70 as enabled. The NAS stays on Management
pending the Servers rollout. Other ports are unmanaged, so check for manual
overrides and leave unused jacks disconnected.

### Synology LACP on switch-01

Bond 1 is active. DSM confirmed the bond and UniFi reported both members
active at 1 Gb/s each with Management untagged. The procedure below documents
the migration from a single link. Do not run preparation again on the bond.

The DS420+ has two 1 Gb/s interfaces. The original migration used
`port_map = "cutover"` and started with `synology_link = "single"`.
The live default is now `"lacp"`. Review a fresh plan before changing
either member. The stack changes UniFi only.

1. Verify DSM admin access from a working Management path, independent
   access to UniFi and a window for an interruption to storage and camera
   recording. Record DSM's IP, mask, gateway, DNS and MTU. Check that
   [SMB3 Multichannel](https://kb.synology.com/en-global/DSM/help/SMBService/smbservice_smb_settings?version=7)
   is off and LAN 2 has no other use. Keep LAN 1 on 15. Patch LAN 2 to
   disabled port 16.
2. Set `synology_link = "prepare"`. Only 16 should change to the same
   untagged Management access profile as 15. Verify both physical links
   at 1 Gb/s, LAN 2's identity and continued access to DSM on LAN 1.
   Stop if either link is missing or LAN 2 conflicts with LAN 1's address.
3. Stage [Create Bond in DSM](https://kb.synology.com/en-us/DSM/help/DSM/AdminCenter/connection_network_linkaggr?version=7)
   under Control Panel → Network → Network Interface. Select LAN 1 and
   LAN 2 with IEEE 802.3ad Dynamic Link Aggregation (Balance-TCP if Open
   vSwitch is already in use). Preserve the static address `10.42.1.10/24`,
   gateway `10.42.1.1`, DNS and MTU. Leave VLAN tagging off. Confirm the
   observed settings agree before continuing.
4. Coordinate the DSM submission with `synology_link = "lacp"`. From
   prepare, expect only 15 to change to aggregate mode with members
   `[15, 16]`. Have the reviewed switch change ready to execute from
   the independent admin connection as soon as DSM accepts the bond.
   Either side may lose NAS connectivity until the other side is ready.
5. Verify both links participate in the same LACP group in UniFi and
   DSM, Management is untagged, DSM and file services work, and camera
   recording has resumed. Check for a clean Terraform plan. Keep the
   `lacp` setting in future runs. For the NetBox handoff, record both
   physical cables, both Management profiles and the logical bond.
   The export supplies names and profiles. Terraform owns LACP membership.

For rollback, coordinate removal of the DSM bond with a return to
`synology_link = "prepare"` on the switch. If only one side changed,
restore that side first. Confirm independent LAN 1 access at the original
IP before disconnecting LAN 2 and returning to `"single"` on the cutover
map. After NetBox handoff, standalone assignments follow the export.

### Staged procedure

The following steps are a record of the completed migration. The old
preparation stage depended on the pre-cutover export and a single NAS
link. Do not replay it on the current wiring. For future moves, trace
the cables in NetBox and review a new plan with the current defaults.

1. **Recover and check.** Leave WAN untouched, OPNsense LAN on 01/1
   and one working switch link (last seen on 01/26 to 02/17). Keep local
   console access. Verify 02/10–12 are free with native Management and
   any required guest tags. Test each with a wired Mac for Management DHCP
   and gateway access. Keep the Mac on 02/10. Move the existing pve-01
   Intel cable to 02/11 and check Proxmox, UniFi and NetBox. Then move
   pve-02 eno1 to 02/12 and check the second host. These temporary ports
   stay outside both stages. Use 01/4 as fallback for pve-01 until cutover.
2. **Prepare.** Clear 01/13, 15, 21, 23 and 02/18 of unrelated clients
   including cameras and APs. Confirm 01/25 is free or the intended X710
   and its traffic fits the Proxmox trunk. In this stack set
   `port_map = "prepare"` in a local, ignored `port-map.auto.tfvars`.
   Use a fresh `terraform plan` and review before `terraform apply`.
   Expect those six destinations to be staged, with 23 temporarily a
   Proxmox trunk. Stop for conflicting overrides, unexpected changes to
   01/1, 01/4, 02/10–12 or 02/17, or unrelated changes. Verify the profiles in UniFi.
3. **Move one cable at a time.** Keep the hosts and Mac on switch-02.
   Move the switch-02 end of the uplink from 17 to 18 if needed, gateway
   from 01/1 to 01/21 and NAS LAN 1 to 01/15. Expect brief interruptions.
   Verify Management, UniFi and VLAN connectivity after each move. If a
   move fails, put that cable back while both paths are available.
4. **Cut over.** Disconnect endpoints whose ports are changing roles.
   Confirm 01/1 and 4 and 02/17 are vacant. Set `port_map = "cutover"`
   in the same file, review a fresh plan and apply only after checking the
   table above. Check both uplinks and Management before connecting clients.
   Move pve-02 to 01/13. Move the pve-01 Intel cable to 01/23 only once
   it needs untagged Management alone. Migrate tagged guests separately
   to 01/25 first if needed. Check each host and its guests before the
   next move. Fall back to 02/11–12 if necessary.
   Patch the APs, cameras, hubs, printer and docks. Verify leases, SSIDs,
   camera streams and controller reachability. Leave the second X710
   unplugged until the host has an active-backup bond. NAS bonding is
   covered above. IDS mirroring is separate work.
5. **Reconcile.** Record the cables, profiles, reserved port descriptions
   and DSM bond in [NetBox](../../../config/netbox/README.md#adding-a-port-profile).
   Run `barn-netbox export` and review the diff. At handoff both the cutover
   and NetBox plans showed no changes. Remove the local `port_map` setting
   and verify the default plan also shows no changes.

Never use the old single-switch export on the current wiring. It assigns
the gateway port to Cameras. Keep independent management access available
during recovery and verify both switches before moving another cable.
