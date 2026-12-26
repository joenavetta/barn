# NetBox

NetBox (`http://netbox.home.cowshed.cc`, the `netbox` VM in
`terraform/stacks/pve-01`) is the source of truth for the machines, the VMs and
the switch port assignments. The Terraform stacks don't talk to NetBox: they
read `terraform/modules/globals/inventory.json`, which `barn-netbox export`
writes from NetBox. So a change starts in NetBox and still lands in git as a
reviewed diff, and the firewall and switch stacks plan fine when the NetBox VM
is down.

```
NetBox UI ──> barn-netbox export ──> inventory.json (PR) ──> globals ──> opnsense, unifi, pve-01
```

## What comes from NetBox

| inventory.json | globals output | Used by | From NetBox |
|---|---|---|---|
| `hosts` | `hosts`, `macs` | opnsense (Dnsmasq names and reservations, firewall aliases), unifi, pve-01 | IP addresses whose DNS name ends in `.home.cowshed.cc`, keyed by the first label. The MAC is the primary MAC of the interface the address is assigned to. |
| `vms` | `vms` | pve-01 (cores, memory, disk) | Virtual machines in cluster `pve`: device (the node), vCPUs, memory (MB), disk (sum of virtual disks, MB / 1000 = GB). |
| `switch_ports` | `switch_ports` | unifi (port name and profile on switch-01 and switch-02) | Interfaces on devices with the Switch role whose **UniFi port profile** custom field is set. The name is the device at the far end of the cable path, traced through patch panels; with no cable, the interface description. The port number is the interface label if that is a number, else the number at the end of its name (`Port 7`, `SFP+ 25`). |

Still in Terraform, not NetBox: which hosts get a Dnsmasq reservation
(`dnsmasq_managed` in stacks/opnsense), VLANs and subnets
(`module.globals.networks`), port profile definitions (stacks/unifi), and each
VM's template and cloud-init.

## Everyday use

1. Change NetBox: move a cable, set a port's **UniFi port profile**, add an
   IP address with a DNS name and a MAC on its interface, resize a VM.
2. `barn-netbox export`. It prints the diff and rewrites `inventory.json`.
   (`--check` only prints it and exits 1 if they differ.)
3. Review `git diff`, plan the stacks it affects, apply, commit.

New static addresses still follow the addressing rule: `.2-.99` in each
VLAN (the opnsense stack's check fails otherwise).

## Hardware inventory

The December 2026 import used the private inventory under
`~/Projects/barn-hardware-inventory/`. The `netbox-seed/` directory there
holds the original scripts, input snapshots and expected Terraform export.
The subsequent type migration and backups are in `netbox-types/` and
`retired-device-types/` in that same folder. These are historical records.
Use NetBox for subsequent changes.

The original 24 wired and passive records include the three PoE access points.
Seven additional clients have minimal records to retain their DNS and DHCP
reservations. Both switches use a virtual `mgmt` interface. The primary
MAC on `switch-02` drives its Terraform-managed Dnsmasq reservation at
`10.42.1.3`. The `switch-01` reservation remains manual in OPNsense.

### Two-switch handoff

NetBox records 16 permanent inter-panel runs, five panel jumpers and
the three runs to the office plate. Office jack 3 serves the printer.
Jacks 1 and 2 are assigned to the work and personal docks. The dock
links were down at handoff, so only their fixed runs are recorded.
The five installed cameras and three APs trace through their panels.

The 32 profiled interfaces include 20 connected switch ports and 12
reservations or disabled ports named by description. Abode on 02/4
and the backup X710 on 02/17 had no link. Confirm a connection before
recording it, then check the exported name against the intended label.
The five Proxmox drives remain in device comments pending physical slot
identification.

Synology LAN 1 and LAN 2 form Bond 1 on 01/15–16. The Management IP
belongs to the bond. Both switch profiles are `Access: management`.
[UniFi Terraform](../../terraform/stacks/unifi/README.md#synology-lacp-on-switch-01)
configures LACP membership.

### UPS monitoring

`ups-01` is an [Eaton Tripp Lite SMART1500LCD](device-types/library/Eaton/Tripp-Lite-SMART1500LCD.yaml)
in inventory. The planned USB cable runs directly from its USB-B port to
`USB (NUT)` on `pve-01`. This is a logical name for the host's USB-A port.
Record the actual socket when connecting the cable, then mark the cable
connected in NetBox. The link uses no switch or patch-panel port.

Network UPS Tools (NUT) setup is pending. The
[NUT compatibility list](https://networkupstools.org/stable-hcl.html?manufacturer=Tripp+Lite)
lists `usbhid-ups` for this model. Verify that `upsc ups-01@localhost`
reports the expected model, power status and battery charge before
enabling automatic shutdown.

### Device types

The model catalog uses the names and layout of the
[community device type library](https://github.com/netbox-community/devicetype-library),
one folder per manufacturer:

- [`device-types/library/`](device-types/library/) holds unchanged copies, from
  library commit `ef53f1eb0`.
- [`device-types/custom/`](device-types/custom/) holds library entries with a
  correction, and models the library doesn't have.

**Load this catalog only into an empty NetBox.** It was written for the planned
rebuild and renames types and ports. The NetBox running before the rebuild
shares some of its slugs, so loading it there would add a second set of ports
to those types.

Use the manufacturer and hardware model from the device label or management
interface. Keep serial numbers, installed components and cables on devices.
The Dell template has one built-in Ethernet port. The USB adapter on
`pve-02` owns `mirror0`.

Use `barn-netbox load device-types` to add missing types and component
templates. This step does not read the workbook. It supports module bays
and their positions, power inputs and panel port mappings. It does not upload
the library's images, install modules or
retrofit existing devices when their type changes.

When a model is confirmed, add its YAML, load the type, and reassign the
existing device in NetBox. Check its interfaces, modules, cables, addresses
and `barn-netbox export --check`. If the interface that holds its address is
renamed, update `IP_INTERFACE` in `lib/python/src/barn/netbox/load.py`.

### Wired camera names

The NetBox device names and DNS labels use the following names. The IPs,
MACs, switch ports and port profiles stay the same.

| Previous label | New label | switch-01 port |
|---|---|---|
| `doorbell-camera` | `front-door-camera` | 14 |
| `porch-camera` | `back-porch-camera` | 16 |

The wireless `screened-porch-camera` is unchanged. The export check verifies
NetBox only. Review the OPNsense plan for the two Dnsmasq address moves and
hostname changes, and the UniFi plan for the two port labels. Investigate
any proposed deletion or replacement before applying.

## Legacy spreadsheet loader

**Do not run the full loader with the original workbook against the current
inventory.** The default `~/Projects/NetworkUpgrade/netbox/cabling.xlsx`
has old camera names, generic panel sizes and deferred devices. Reusing it
can create duplicates or overwrite hardware assignments. The loader does
not restore modules. Use a NetBox database backup for disaster recovery.

```bash
barn-netbox load --help
barn-netbox export --check
```

`load` creates, in order:

1. `device-types` loads the model catalog described above. Patch
   panels use the NetBox 4.5+ `port-mappings` format.
2. `sites`: site `Home`, the locations and roles from the spreadsheet, and rack
   `rack-01` in Basement.
3. `devices` reads the Devices sheet and adds missing Wi-Fi devices
   from `RESERVATION_CLIENTS` when they have a MAC in `inventory.json`.
   The spreadsheet must use the exact manufacturer and model from the catalog.
4. `cables`: the Cables sheet, then a direct cable for every Port Plan row that
   lands on a switch port. The legacy loader omits intermediate panels. Replaying it would
   conflict with the live traced paths.
5. `port-profiles`: the **UniFi port profile** custom field (a drop-down of the profiles
   stacks/unifi defines) and its value on each switch port in
   `inventory.json`.
6. `vms`: cluster `pve` (type Proxmox VE) with pve-01, and the VMs in
   `inventory.json`, each with a disk and an `eth0`.
7. `addresses`: IP addresses with DNS names and descriptions, MACs, and primary IPs.
   Addresses for services that don't exist yet are left unassigned with
   status Reserved.

Each numbered item is a step you can run alone (`barn-netbox load --help`
lists them), e.g. `barn-netbox load device-types` after adding a YAML, or
`barn-netbox load cables port-profiles`. Steps always run in the order above,
and a step that needs an earlier one's objects says which to run first. Only
the sites, devices, cables and port-profiles steps read the spreadsheet.

It matches by name and updates fields that differ. The device-type step
only creates missing types and port templates.

Proxmox reports the MS-03's ports as `nic0` through `nic3`. In the catalog they
are `ethernet-2/1` (i226-LM), `ethernet-2/2` (RTL8127), `sfpp-1/1` and
`sfpp-1/2` (X710), respectively.
The loader maps both the host and its AMT address to `ethernet-2/1`. Verify the
physical SFP+ port order before labeling the cables.

## Adding a port profile

Add it to stacks/unifi (`local.trunks` or `local.access`) and to
`PORT_PROFILES` in `lib/python/src/barn/netbox/load.py`, then add the choice
to the **UniFi port profiles** choice set in NetBox. The unifi stack fails its plan if
NetBox names a profile it doesn't define.

For the [two-switch move](../../terraform/stacks/unifi/README.md#staged-procedure),
the choice set now includes `Access: management`, `Trunk: switch` and
`Disabled`. Keep the historical port numbers
above as import history. Record permanent panel runs and jumpers even if
a jack has no device. Add patch cords and endpoints as verified. For a
profiled port without a cable, use the approved port name as its interface
description. Do not rerun the original workbook load to make these changes.
