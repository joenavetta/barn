# pve-01

Guests on pve-01 (MS-03). State prefix `stacks/pve-01`.

```bash
cp terraform.tfvars.example terraform.tfvars   # set the UniFi OS Server link
terraform init -backend-config=../../backend.hcl
terraform plan
```

## Management certificate

The [dedicated certificate stack](../proxmox-acme.md) owns the ACME
registration, DNS plugin and certificate separately for each standalone
host. On a fresh installation, issue and verify the certificate before
running this guest stack. Check that `https://pve-01.home.cowshed.cc:8006/`
resolves to `10.42.1.21` and serves a trusted certificate for that name.
See [#32](https://github.com/joenavetta/barn/issues/32) for guest provider verification.

## Prerequisites

- A Debian 13 cloud-init template. `unifi` and `netbox` were cloned from VMID
  9000, still the default of `debian_template_vm_id`. That template predates
  the [pinned templates](../../../config/proxmox/README.md) and only matters
  if a VM is rebuilt. A reinstalled node won't have it: run
  `barn-pve-templates pve-01` and set `debian_template_vm_id` to the `vm_id` in
  `config/proxmox/templates.json`. New guests should use
  `module.globals.proxmox_templates`.
- Changing the template never replaces an existing VM, because
  `modules/proxmox-vm` ignores changes to `clone`.
- The `local` datastore allows the `snippets` content type. `barn-pve-templates`
  enables it; otherwise run
  `pvesm set local --content iso,vztmpl,backup,import,snippets`. Snippets upload
  over SSH as `root` through your SSH agent.
- `module.globals.ssh_public_keys` holds your admin key, or the VM has no SSH
  login.

## Host network

Use `vmbr0` for guests on Management and `vmbr1` with a VLAN tag for guests on
any other network.

| Bridge | Host ports | Traffic |
|--------|------------|---------|
| `vmbr0` | `nic0` (i226-LM) | Untagged Management only. Holds the host address, 10.42.1.21 |
| `vmbr1` | `bond0`: `nic2` (X710-0, primary) and `nic3` (X710-1, no link yet) | Tagged guest VLANs. VLAN-aware, no host address, allows only VLAN 40 so far |

`bond0` is active-backup. The [UniFi port map](../unifi/README.md#two-switch-move)
lists the switch port for each link. `vmbr0` is on an access port, so a tagged
guest there gets no network.

In Terraform, set both inputs on the guest module. They default to `vmbr0` and
untagged.

```hcl
bridge  = "vmbr1"
vlan_id = module.globals.networks.iot.vlan
```

The bridges and bond are configured by hand in `/etc/network/interfaces`, not
by Terraform, so a reinstalled node needs them set up again:

```text
auto bond0
iface bond0 inet manual
	bond-slaves nic2 nic3
	bond-mode active-backup
	bond-miimon 100
	bond-primary nic2

auto vmbr1
iface vmbr1 inet manual
	bridge-ports bond0
	bridge-stp off
	bridge-vlan-aware yes
	bridge-vids 40
```

To allow another VLAN, enable it on OPNsense and the switch first
([#35](https://github.com/joenavetta/barn/issues/35)). Then add its ID to
`bridge-vids` (space separated), run `ifreload -a` as root, and check that
`bridge vlan show dev bond0` lists it. Have
AMT or a local console ready,
because a mistake in this file can cut off the host.

Management, `unifi` and `netbox` depend on `nic0` alone. Redundancy for them is
tracked in [#56](https://github.com/joenavetta/barn/issues/56).

## unifi: UniFi OS Server

VM at 10.42.1.5 in Management, `unifi.home.cowshed.cc`. Cloud-init installs
Podman and runs the UniFi OS Server installer on first boot, which takes a few
minutes after Terraform finishes. Progress is in
`/var/log/cloud-init-output.log`; rerun `/usr/local/sbin/install-unifi-os-server`
if it failed.

After it is up:

1. Open `https://10.42.1.5:11443/`, finish setup, and save the local admin as
   `unifi.web.admin` in 1Password.
2. Adopt the switch and APs. On the Management network they find it by L2
   discovery; otherwise SSH to the device and run
   `set-inform http://10.42.1.5:8080/inform`.
3. Create the `unifi.api.terraform` API key for the `unifi` stack.

Ports devices need to reach: 8080/tcp (inform), 3478/udp (STUN),
10001/udp (discovery). Web UI: 11443/tcp.

UniFi OS updates itself from its UI. Changing `unifi_os_server_url` later only
matters for a rebuilt VM.

## netbox: NetBox

VM at 10.42.1.6 in Management, `netbox.home.cowshed.cc`, web UI on port 80.
It moves to the Servers VLAN (10.42.30.34) when that exists. Cloud-init
installs Docker and [netbox-docker](https://github.com/netbox-community/netbox-docker)
(`var.netbox_docker_version`, image `var.netbox_image_tag`) in
`/opt/netbox-docker` and starts NetBox, its worker, Postgres and Valkey. The
first start runs the database migrations and takes several minutes; follow it
with `cd /opt/netbox-docker && sudo docker compose logs -f netbox`. Rerun
`/usr/local/sbin/install-netbox` if cloud-init failed.

The database and Redis passwords, Django `SECRET_KEY` and API token pepper are
generated on the VM on first boot (`/opt/netbox-docker/env/*.env`). They never
pass through Terraform or 1Password; a VM backup keeps them with the data.

Its size (vCPUs, RAM, disk) comes from NetBox's own record of the VM, like
unifi's.

After it is up (see `config/netbox/README.md` for the rest):

1. Create the admin user and save it in 1Password as `netbox.web.admin`:
   `cd /opt/netbox-docker && sudo docker compose exec netbox /opt/netbox/netbox/manage.py createsuperuser`
2. In NetBox, Admin > API Tokens > Add: a v2 token with write enabled for that
   user. Store the whole `nbt_<key>.<token>` value as `netbox.api.barn`:
   `pbpaste | barn-op new-item ApiCredentials netbox api barn --target netbox --description "barn-netbox API token"`

Upgrade on the VM: pick a netbox-docker release and its image tag, then
`cd /opt/netbox-docker && sudo git fetch --depth 1 origin tag <release> && sudo git checkout <release>`,
set `VERSION=<tag>` in `.env`, and `sudo docker compose pull && sudo docker compose up -d`.
Read the NetBox release notes first; a VM snapshot makes it reversible. Then
update the two variables so a rebuilt VM gets the same versions.
