# bin

Commands for this repo, flat in one folder and named `barn-<type>`, so the
folder can go on `PATH` and every command works from any directory. Commands
with sub-commands are thin shell wrappers around Python code in
[`../lib/python/`](../lib/python/), run with [uv](https://docs.astral.sh/uv/)
(the first run creates the virtualenv).

```bash
export PATH="$HOME/src/github.com/joenavetta/barn/bin:$PATH"   # e.g. in ~/.zshrc
```

| Command | What it does |
|---------|--------------|
| `barn-cf rotate <item> [--dry-run] [--skip-push]` | Roll a Cloudflare account API token (same token and permissions, new secret; the old one dies at once), save it to the 1Password item, and push it to its consumer. |
| `barn-cf link <item> --account-id ID` / `barn-cf show <item>` | Record a token's account ID and token ID on its item (once); show its name, status and last rotation. |
| `barn-netbox export [--check]` | Write `terraform/modules/globals/inventory.json` (hosts, MACs, VMs, switch port profiles) from NetBox, the source of truth. `--check` only shows the diff. See [config/netbox/README.md](../config/netbox/README.md). |
| `barn-netbox load [STEP ...] [--cabling FILE]` | Legacy spreadsheet loader. The default workbook predates the hardware import and can overwrite current assignments. See [NetBox procedures](../config/netbox/README.md#legacy-spreadsheet-loader) before use. |
| `barn-op new-item <category> <item> [--target T] --description "..."` | Create a 1Password item. Category is `Login`, `Password`, `SshKey` or `ApiCredentials` (any case). See `barn-op new-item login --help` for category options. Use `--dry-run` to preview. |
| `barn-op list-items [--system S] [--access A] [--category C] [--target T] [--json]` | Filter by title, category or target tag. Shows metadata only. |
| `barn-op proxmox-token <node>` | Create the Terraform user, role, and token on a Proxmox node over SSH and store it as `proxmox.<node>.api.terraform`. |
| `barn-op completion {zsh,bash}` | Print a shell completion script (see below). |
| `barn-pve-templates <node> [--check]` | Prepare the pinned Debian VM and LXC templates on a Proxmox node over SSH. Safe to rerun; never replaces a guest or template. `--check` only reports. Plain bash, needs `jq`. See [config/proxmox/README.md](../config/proxmox/README.md). |

## 1Password item names

See [Naming secrets in 1Password](../docs/secrets.md) for the access types,
1Password categories and descriptions of the migrated items.

Use `<system>.[<instance>.]<access>.<name>` in the `barn` vault. Start with
the system the credential accesses. Include the instance for a specific host.
Use lowercase letters, digits and hyphens within each segment. Both `barn-op`
and `barn-cf` accept dotted titles or separate words.

| Example | Meaning |
|---------|---------|
| `proxmox.pve-01.login.root` | Root login shared across interfaces on one host |
| `intel-remote-management.pve-01.login.admin` | Hardware management account on the same host |
| `unifi.login.devices` | Console-generated account for adopted switches and APs |
| `unifi.web.admin` | Console web account |
| `cloudflare.api.terraform-dns` | Cloudflare API credential for Terraform DNS |
| `proton.smtp.proxmox` | SMTP credential used by Proxmox |

Use `login` for shared or general access, `web` or `ssh` for an interface-specific
login. End with the account name, or the scope for a generated shared account.
For API credentials, use the consumer or purpose. Keep the username in its field.

`--system` and `--access` match the first and next-to-last title segments.
`--service` and `--subsystem` are aliases. The `--target` filter reads the
target tag, which defaults to the system. See the
[tag examples](../docs/secrets.md#match-tags-to-the-title) for how the tags
correspond to the item title.

## 1Password access

`barn-op` and `barn-cf` use the [1Password Python SDK](https://github.com/1Password/onepassword-sdk-python).
If a read-only 1Password service account token is set up (in the macOS
Keychain),
commands that only read use it and there's no prompt. Commands that create or
update items (`new-item`, `proxmox-token`, `barn-cf rotate` and `link`), and
every command when there's no token, use desktop app auth with a Touch ID
prompt; turn on **Settings > Developer > Integrate with other apps** in the
1Password app for that. `BARN_OP_AUTH` picks between
them (`auto`, `service-account`, `desktop`).
Defaults (vault, account, auth, domain) are in
[`config/barn.env`](../config/barn.env). The launchers load that file with
`lib/shell/barn-env.sh`, and any variable already set in your shell wins, e.g.
`BARN_OP_VAULT=Scratch barn-op list-items`. Secrets are never taken as command-line arguments: SSH keys and
passwords are generated locally and sent straight to 1Password, and tokens
you paste are read from stdin or a hidden prompt.

```bash
barn-op --help
barn-op new-item SshKey home ssh admin --target home --description "Joe's admin key for all hosts"
pbpaste | barn-op new-item ApiCredentials proton smtp proxmox --target proton \
    --username notifications@cowshed.cc --description "Proxmox notification email"
barn-op proxmox-token pve-01
barn-op list-items --target proton
```

## Shell completion

`barn-op` completion is a static script generated from its options, so Tab
is instant. Set it up once for zsh:

```bash
mkdir -p ~/.zfunc && barn-op completion zsh > ~/.zfunc/_barn-op
# in ~/.zshrc, before compinit runs:
fpath=(~/.zfunc $fpath)
```

Re-run the first line after pulling changes that add or rename options.
Categories complete in lowercase (`login`, `sshkey`, ...); any case still works
when typed.
