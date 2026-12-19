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
| `switch_ports` | `switch_ports` | unifi (port name and profile per switch-01 port) | Interfaces on devices with the Switch role whose **UniFi port profile** custom field is set. The name is the device at the far end of the cable path, traced through patch panels; with no cable, the interface description. The port number is the interface label if that is a number, else the number at the end of its name (`Port 7`, `SFP+ 25`). |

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

## First load

Once the VM is up and the admin user and `netbox.api.barn` token exist (see
`terraform/stacks/pve-01/README.md`):

```bash
barn-netbox load            # --cabling defaults to ~/Projects/NetworkUpgrade/netbox/cabling.xlsx
barn-netbox export --check  # should report "up to date"
```

`load` creates, in order:

1. `device-types`: manufacturers and device types from `device-types/`: `library/` holds files
   copied unchanged from the
   [community devicetype-library](https://github.com/netbox-community/devicetype-library),
   `custom/` holds barn's own (patch panel, generic endpoint, PoE camera, Wi-Fi
   client, VP2420, MS-03, OptiPlex 7070, Fios ONT). Patch panels use the
   NetBox 4.5+ `port-mappings` format.
2. `sites`: site `Home`, the locations and roles from the spreadsheet, and rack
   `rack-01` in Basement.
3. `devices`: devices from the spreadsheet's Devices sheet, plus a generic Wi-Fi client
   device for each Wi-Fi-only host in `inventory.json` (phone, Apple TV,
   Wi-Fi cameras).
4. `cables`: the Cables sheet, then a direct cable for every Port Plan row that
   lands on a switch port. Patch panels in between aren't recorded yet; when
   you trace a run, replace the direct cable with the panel chain (the
   spreadsheet's README sheet shows how) and the export still names the port
   after the device at the end.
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

It matches by name and only adds what's missing or fixes fields that differ,
so it's safe to rerun. Device types and their port templates are only ever
created, never changed.

The MS-03's interface names (`i226-LM`, `x710-0`, `x710-1`, `rtl8127`) are
placeholders from the spreadsheet; rename them in NetBox to what Proxmox shows
(`ip link`) once you've checked.

## Adding a port profile

Add it to stacks/unifi (`local.trunks` or `local.access`) and to
`PORT_PROFILES` in `lib/python/src/barn/netbox/load.py`, then rerun
`barn-netbox load` to update the drop-down. The unifi stack fails its plan if
NetBox names a profile it doesn't define.
