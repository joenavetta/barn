# Systems of record

Each network setting has one system of record: the place where you make a
change. Everything downstream is a copy that Terraform or a person updates.

- **NetBox** owns what exists: devices, cables, addresses, switch port
  assignments and VM sizes.
- **This repo** owns how the network behaves: VLANs, firewall rules, SSIDs,
  port profile definitions and which hosts get a DHCP reservation.
- **OPNsense and UniFi** run that configuration. They are the system of record
  only for the settings Terraform can't manage or doesn't manage yet, listed
  below.

Credentials are separate. They live in 1Password, described in
[Secrets in 1Password](secrets.md).

```
NetBox ──> barn-netbox export ──> inventory.json ─┐
                                                  ├──> Terraform ──> OPNsense, UniFi, Proxmox
Repo (.tf files) ─────────────────────────────────┘
```

Terraform never talks to NetBox. It reads the committed export,
`terraform/modules/globals/inventory.json`, so a NetBox change has no effect
until it is exported and applied. Don't edit that file by hand, because the
next export overwrites it.

## Who owns what

### Devices and addresses

| Item | System of record | Reaches the network through |
|---|---|---|
| Devices, models, serials, racks, modules and power | NetBox | Nothing. Documentation only |
| Cables and patch panel paths | NetBox | The unifi stack, which names each managed port after the device at the far end |
| Fixed IP address and DNS name | NetBox | The opnsense stack for hosts in `dnsmasq_managed` or `dnsmasq_dns_only`. Other names are only used inside Terraform, such as in firewall aliases |
| MAC address | NetBox, as the interface's primary MAC | The opnsense stack, for DHCP reservations. AP and switch-01 MACs are also in `stacks/unifi/devices.tf` |
| Which hosts get a reservation or DNS name | Repo, `stacks/opnsense/dnsmasq.tf` | The opnsense stack |
| Phones and other clients left out of NetBox | Repo, `extra_clients` in `stacks/opnsense/main.tf` | The opnsense stack |
| Addresses held for planned services | NetBox, with status Reserved | Terraform, once the service is built |
| VM node, vCPUs, memory and disk | NetBox | The pve-01 stack |
| VM template, cloud-init and network settings | Repo, `stacks/pve-01` | The pve-01 stack |

### Networks and firewall

| Item | System of record | Reaches the network through |
|---|---|---|
| VLAN IDs, names, subnets and gateways | Repo, `networks` in `modules/globals/outputs.tf` | The opnsense and unifi stacks. NetBox has no VLAN or prefix records |
| VLANs turned on | Repo, `networks_enabled` in both stacks. Keep them the same | The opnsense and unifi stacks |
| Firewall rules and aliases | Repo, `stacks/opnsense/firewall.tf` and `main.tf` | The opnsense stack |
| Management firewall rule | OPNsense, its default "LAN to any" rule | Set by hand until [#59](https://github.com/joenavetta/barn/issues/59) |
| Interface assignments and gateway addresses | OPNsense | Set by hand until [#65](https://github.com/joenavetta/barn/issues/65) for the VLANs. LAN and WAN stay manual. Copy the `optN` identifier to `interfaces` in `stacks/opnsense/variables.tf` |
| DHCP ranges | OPNsense, following the `.100`–`.199` rule in `modules/globals` | Set by hand until [#65](https://github.com/joenavetta/barn/issues/65) |
| Dnsmasq entries for `switch-01`, `pve-01`, `pve-02` and `unifi` | NetBox for the address, OPNsense for the entry | Set by hand until they are imported. Update both |
| Unbound, mDNS repeater and other plugins | OPNsense | Set by hand |

### Switches and Wi-Fi

| Item | System of record | Reaches the network through |
|---|---|---|
| Port assignment: which profile a port uses | NetBox, the **UniFi port profile** field on the switch interface | The unifi stack |
| Port name | NetBox, from the cable path, or the interface description if there's no cable | The unifi stack |
| Port profile definitions | Repo, `stacks/unifi/main.tf` | The unifi stack |
| Synology LACP bond | Repo, `synology_link` in `stacks/unifi/variables.tf`, and DSM | The unifi stack for the switch side. DSM is set by hand |
| SSID names, bands and security | Repo, `stacks/unifi` | The unifi stack |
| Wi-Fi passphrases | 1Password, `unifi.wifi.*` | The unifi stack |
| AP names in the UniFi console, and band steering | Repo, `stacks/unifi/devices.tf` | The unifi stack |
| Ports with no profile in NetBox | UniFi | Not managed. A manual override stays until someone clears it |
| Adoption, firmware, radio settings and console accounts | UniFi | Set by hand |

## How to make a change

Most changes follow one of these three paths.

### Change NetBox

1. Edit it in the [NetBox web interface](http://netbox.home.cowshed.cc).
2. On a branch, run `bin/barn-netbox export` and review the diff. It includes
   every NetBox change since the last export, not only yours.
3. Run `terraform plan` in the stacks that use what changed.
4. Open a PR, merge it, then apply from an up-to-date `main`.

A change to documentation-only data ends at step 1. `bin/barn-netbox export
--check` shows whether anything is waiting to be exported.

### Change the repo

Edit the `.tf` file, plan, open a PR, merge and apply. NetBox isn't involved.

### Change OPNsense or UniFi by hand

Do this only for the items marked "set by hand" above. If you change something
Terraform manages, the next apply reverts it. After an emergency fix in either
console, make the same change in NetBox or the repo, then plan until it shows
no changes.

## Common changes

Where a row lists more than one stack, apply them in the order shown.

| To do this | Change | Then apply |
|---|---|---|
| Give a device a fixed address | NetBox: add the IP (`.2`–`.99`) with a `.home.cowshed.cc` DNS name and assign it to the interface. Set the interface's primary MAC. Repo: add the name to `dnsmasq_managed` | opnsense |
| Move a device to another switch port | NetBox: move the cable and set the port profile on the new port. See [Clearing a port](#clearing-a-port) for the old one | unifi |
| Rename a device | NetBox: device name and DNS name. Repo: any list that uses the name, plus a `moved` block for its reservation | opnsense, unifi |
| Rename an access point | NetBox: device name. Repo: its key and `name` in `devices.tf`, plus a `moved` block | unifi |
| Resize a VM | NetBox: the virtual machine or its virtual disk | pve-01 |
| Add a firewall rule | Repo: append to `rules` in `firewall.tf`. Rule keys include their position, so inserting one higher up recreates the rules below it | opnsense |
| Turn on a planned VLAN | Repo: `networks_enabled` in both stacks. OPNsense: assign the interface, add the DHCP range, then record its `optN`. See the [opnsense README](../terraform/stacks/opnsense/README.md) | opnsense, opnsense again for the rules, unifi |
| Add a port profile | Repo: `stacks/unifi/main.tf` and `PORT_PROFILES` in `load.py`. NetBox: add the choice. See [Adding a port profile](../config/netbox/README.md#adding-a-port-profile) | unifi |
| Change a Wi-Fi passphrase | 1Password: the `unifi.wifi.*` item | unifi |

### Clearing a port

Removing a port's profile in NetBox stops Terraform managing it, but can leave
the old settings on the switch. Set the profile to `Disabled` to shut the port
off, or give it a new profile.

## Checking for drift

| Check | What it finds |
|---|---|
| `bin/barn-netbox export --check` | NetBox changes that haven't been exported |
| `terraform plan` in `stacks/opnsense` and `stacks/unifi` | Changes made in a console to something Terraform manages, or merged changes that haven't been applied |

Neither check covers settings made by hand. Compare those with the tables
above when something looks wrong.

## More detail

- [NetBox](../config/netbox/README.md): export rules and hardware inventory
- [opnsense stack](../terraform/stacks/opnsense/README.md): manual steps for each VLAN
- [unifi stack](../terraform/stacks/unifi/README.md): port map, SSIDs and LACP
