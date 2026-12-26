# Naming secrets in 1Password

Store homelab credentials in the `barn` vault. Start each title with **the
system the credential gives access to**. For example, Proxmox sends email
through Proton, so its SMTP credential is `proton.smtp.proxmox`. Searching for
`proton` finds the account, and the last word tells you who uses it.

## Build the title

| Scope | Pattern | Example |
|---|---|---|
| A service | `<system>.<access>.<name>` | `unifi.web.admin` |
| A specific host or instance | `<system>.<instance>.<access>.<name>` | `proxmox.pve-01.login.root` |

Use lowercase letters and digits. Join words within a segment with a single
hyphen. Separate segments with dots. Omit the instance when it doesn't help
identify the credential.

- **System** identifies where you sign in or send the request. The Proxmox
  operating environment and Intel remote management have separate logins on
  the same machine, so they start with different system names.
- **Instance** identifies the host or installation, such as `pve-01`.
- **Access** describes how you use the credential. Choose from the examples below.
- **Name** identifies the account for a login, the consumer or purpose for a
  token, or the network for a Wi-Fi passphrase. For a generated account shared
  across devices, use its scope, such as `devices`. Keep the actual username
  in the username field.

## Choose the access type and category

The access type belongs in the title. The 1Password category determines which
fields hold the credential.

| Access | When to use it | Category in `barn-op` |
|---|---|---|
| `login` | General account, shared across interfaces or with no confirmed interface restriction | `Login` |
| `web` | Web-only account | `Login` |
| `ssh` | SSH-only password login or SSH key pair | `Login` or `SshKey` |
| `api` | API key or token | `ApiCredentials` |
| `smtp` | Token for sending mail | `ApiCredentials` |
| `oauth` | OAuth client ID and secret | `ApiCredentials` |
| `wifi` | Wireless network passphrase | `Password` |

If one password works in the web UI and at the command line, keep one
`login` item. For example, `proxmox.pve-01.login.root` covers the root
account on that node. Describe the known interfaces in the notes.

## Match tags to the title

`barn-op` uses three tags. For `proxmox.pve-01.api.terraform`, they are
`service/proxmox`, `subsystem/api` and `target/proxmox`. The host stays in
the title. Filtering on `subsystem/api` finds API credentials across systems
whether or not the title includes a host.

| Tag | Value |
|---|---|
| `service/<system>` | First segment of the title |
| `subsystem/<access>` | Next-to-last segment, such as `login`, `web` or `api` |
| `target/<target>` | System the credential accesses. Defaults to the first segment unless `--target` overrides it. |

## Write the description

Use one or two sentences in the item's notes. Say who uses the credential,
what it lets them do, and which host or devices it covers. Mention who
generates it when that helps someone find the right place to change it.
Keep passwords, tokens and private keys out of titles, tags and notes.

`barn-op new-item` saves `--description` in the notes. This example previews
the title and description without creating an item or reading a password.

```bash
bin/barn-op new-item Login proxmox.pve-01.login.root --username root \
  --description "Root account for the Proxmox web UI and local console on pve-01." \
  --dry-run
```

## Item descriptions

These tables list every item in the vault, checked on 26 December 2026. An
item can exist before the service that uses it is deployed. Those are marked
**Not in use yet**.

### Logins

| Item | Description |
|---|---|
| `camera.hikvision.login.admin` | Shared camera administrator for the driveway, back deck and back porch. Used for direct access and by Synology Surveillance Station. |
| `camera.reolink.login.admin` | Shared camera administrator for the front door and garage. Used for direct access and by Synology Surveillance Station. |
| `intel-remote-management.pve-01.login.admin` | Intel AMT administrator for remote power and console access to pve-01, even when Proxmox is down. |
| `netbox.web.admin` | Administrator account for managing devices, addresses and inventory in the NetBox web interface. |
| `opnsense.login.root` | Root account for the OPNsense firewall web interface and console. |
| `proxmox.pve-01.login.root` | Root account for the Proxmox web UI and local console on pve-01. The [certificate stack](../terraform/stacks/proxmox-acme.md) also signs in with it. |
| `proxmox.pve-02.login.root` | Root account for the Proxmox web UI and local console on pve-02. The [certificate stack](../terraform/stacks/proxmox-acme.md) also signs in with it. |
| `unifi.login.devices` | UniFi generates this shared account for adopted switches and access points. Use it for direct device access, including SSH. |
| `unifi.web.admin` | Local Super Admin for the UniFi OS Server web interface. The separate UI.com account owns the console in the cloud. |

### API and mail credentials

| Item | Description |
|---|---|
| `cloudflare.api.barn-token-admin` | `barn-cf` uses this token with Account API Tokens Write permission to rotate Cloudflare account tokens. |
| `cloudflare.api.caddy-acme` | **Not in use yet** ([#41](https://github.com/joenavetta/barn/issues/41)). Cloudflare token for Caddy to complete ACME DNS-01 challenges when issuing or renewing TLS certificates. |
| `cloudflare.api.proxmox-acme` | Both standalone Proxmox hosts use this account-owned token for DNS-01. Zone Read and DNS Write are limited to `cowshed.cc`. After rotation follow the [certificate runbook](../terraform/stacks/proxmox-acme.md). |
| `cloudflare.api.terraform-dns` | Cloudflare token for Terraform to manage DNS records for `cowshed.cc`. The `cloudflare` stack reads it but declares no records yet. |
| `netbox.api.barn` | NetBox token for `barn-netbox` to load data and export the inventory used by Terraform. |
| `opnsense.api.terraform` | Terraform uses this administrative API key and secret to manage OPNsense firewall rules, DNS and DHCP reservations. |
| `proton.smtp.proxmox` | **Not in use yet.** Proton SMTP token for Proxmox notification emails through `smtp.protonmail.ch` on port 587. Neither node has an SMTP notification target. |
| `proxmox.pve-01.api.terraform` | Terraform uses the Proxmox API at `https://pve-01.home.cowshed.cc:8006/` with the `TerraformProv` role on `/` and privilege separation off. The credential field holds the full token ID and secret joined by an equals sign. |
| `proxmox.pve-02.api.terraform` | Terraform uses the Proxmox API at `https://pve-02.home.cowshed.cc:8006/` with the `TerraformProv` role on `/` and privilege separation off. The credential field holds the full token ID and secret joined by an equals sign. |
| `unifi.api.terraform` | Terraform uses this administrative UniFi Network API key to manage networks, wireless settings and switch ports. |

### Wi-Fi passphrases

| Item | Description |
|---|---|
| `unifi.wifi.cameras` | Wi-Fi passphrase for cameras joining `cowshed-cameras` on the Cameras network (VLAN 50). |
| `unifi.wifi.guest` | Wi-Fi passphrase for visitors joining `cowshed-guest` on the Guest network (VLAN 60). |
| `unifi.wifi.home` | Wi-Fi passphrase for household devices joining `cowshed` on the Trusted network (VLAN 20). |
| `unifi.wifi.iot` | Wi-Fi passphrase for smart devices joining `cowshed-iot` on the IoT network (VLAN 40). |

### Planned items

[Terraform globals](../terraform/modules/globals/outputs.tf) also name
`tailscale.oauth.terraform`, a Tailscale OAuth client for
[#58](https://github.com/joenavetta/barn/issues/58). The item doesn't exist
yet and no stack reads it.

## Secrets kept outside the vault

| Secret | Where it is |
|---|---|
| 1Password service account token (read-only) | macOS Keychain, as `barn.op.service-account`. See the [CLI guide](../bin/README.md#1password-access). |
| Admin SSH private key | The 1Password SSH agent, from an item outside the `barn` vault. The public key is `ssh_public_keys` in [Terraform globals](../terraform/modules/globals/outputs.tf). |
| NetBox database and Redis passwords, Django secret key and API token pepper | Generated on the `netbox` VM in `/opt/netbox-docker/env/`. Only a VM backup keeps them. |
| Terraform state | Private Google Cloud Storage bucket. State can contain secrets, so treat it as one. See [State](../terraform/README.md#state). |

## Find and maintain items

Run these commands from the repository root to list metadata without secret values.

```bash
bin/barn-op list-items --system proxmox
bin/barn-op list-items --access login
bin/barn-op list-items --system cloudflare --access api
```

Use `--system` and `--access` to search titles. The `--target` filter reads
the target tag. See the
[CLI guide](../bin/README.md#1password-access) for authentication and command options.

### Rotate a credential

Update the existing item and keep its title, because Terraform and the CLI
tools look items up by exact title.

| Item | How to rotate |
|---|---|
| `cloudflare.api.*` | Run `bin/barn-cf rotate <item>`. The old secret stops working at once. The item needs its Cloudflare IDs first, from `bin/barn-cf link`. Only `cloudflare.api.proxmox-acme` has them so far. |
| `cloudflare.api.proxmox-acme` | Rotate as above, then straight away increment `data_wo_version` and apply both certificate stacks. `barn-cf` doesn't do this step or warn about it, and certificate renewal fails until it's done. See the [certificate runbook](../terraform/stacks/proxmox-acme.md). |
| `proxmox.<node>.api.terraform` | Delete the token on the node and archive the item, then run `bin/barn-op proxmox-token <node>`. |
| `opnsense.api.terraform`, `unifi.api.terraform`, `netbox.api.barn` | Create a new key in that system's web interface, update the item, check that a plan or `bin/barn-netbox export --check` works, then delete the old key. |
| `unifi.wifi.*` | Update the item, then plan and apply the `unifi` stack. Every device on that network has to rejoin. |
| Logins | Change the password in the system, then update the item. |

### Rename an item

Update every place that names it:

- [Terraform globals](../terraform/modules/globals/outputs.tf)
- [Command defaults](../config/barn.env), and the matching fallbacks in
  [`barn.cf`](../lib/python/src/barn/cf/cli.py) and
  [`barn.netbox`](../lib/python/src/barn/netbox/api.py)
- [Cloudflare rotation hooks](../lib/python/src/barn/cf/hooks.py)
- The `op read` commands in the [certificate runbook](../terraform/stacks/proxmox-acme.md)
  and the [pve-02 README](../terraform/stacks/pve-02/README.md)
- This page and the [CLI guide](../bin/README.md)
