# pve-02

This stack checks the standalone OptiPlex 7070 before managing guests.
The GCS state prefix is `stacks/pve-02`. A plan reads the node and fails if
the disk or snippet datastore is disabled, inactive or missing the required
content type. No guests or templates are declared here yet.

## Plan from the admin Mac

Use a network with access to Management. Start in the repository root with
the SSH agent unlocked and the [backend](../../README.md#state) configured.

The guest provider verifies TLS for `pve-02.home.cowshed.cc` on port 8006.
On a new install, issue the management certificate with the
[dedicated certificate stack](../proxmox-acme.md) before running this
stack. Check the hostname, trust chain and management address from the
admin Mac. Expect HTTP 200 from `10.42.1.22`.

```bash
curl -fsS -o /dev/null -w '%{http_code} %{remote_ip}\n' https://pve-02.home.cowshed.cc:8006/
```

If verification fails, check DNS and the certificate on the node.
Keep TLS verification enabled while troubleshooting.

Once the endpoint is trusted, run the plan from the repository root.

```bash
. lib/shell/op-env.sh
cd terraform/stacks/pve-02
terraform init -backend-config=../../backend.hcl
terraform validate
terraform plan
```

Expect the node read to report `pve-02` and the initial plan to show no
changes. No apply is needed to check access.

## Prepare a new installation

1. In NetBox, confirm an active hypervisor called `pve-02` with primary
   `10.42.1.22/24` and DNS name `pve-02.home.cowshed.cc`. Assign it to
   the NetBox `pve` cluster so the VM export can associate guests with the
   device. This is inventory membership only. Keep the host standalone.
2. Verify the SSH host key and authorize the administrator's public key
   for root. Confirm that the agent can sign without a password prompt.
   The onboard interface is recorded as `eno1` in NetBox and named `nic0`
   by Proxmox. Expect `vmbr0` up on `nic0`, Management untagged, and
   `local-lvm` active with `images` enabled. Leave the IDS adapter unused.

   ```bash
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes root@pve-02.home.cowshed.cc \
     'hostname -s; ip -br addr show vmbr0; ls /sys/class/net/vmbr0/brif; pvesm status --content images'
   ```

3. Enable cloud-init snippets on the existing directory store. Run on
   pve-02 as root. Preserve the existing content types on each run.

   ```bash
   set -eu
   content=$(pvesh get /storage/local --output-format json | python3 -c '
   import json, sys
   store = json.load(sys.stdin)
   assert store["type"] == "dir" and store["path"] == "/var/lib/vz"
   print(store["content"])')
   test -n "$content"
   case ",$content," in
     *,snippets,*) ;;
     *) pvesm set local --content "$content,snippets" ;;
   esac
   mkdir -p /var/lib/vz/snippets
   test -w /var/lib/vz/snippets
   pvesm status --content snippets
   ```

4. Joe creates the credential once from the repository root using
   `bin/barn-op proxmox-token pve-02`. This creates `terraform@pve`,
   grants `TerraformProv` on `/` and stores the API credential directly in
   [the barn vault](../../../docs/secrets.md). The token inherits the
   user's privileges. If the item or token already exists, check both
   before considering rotation. The provider uses the root SSH agent
   separately for snippet uploads.
5. Run the plan above. The provider has no Linux bridge data source.
   Check the Terraform token's bridge access over HTTPS. Expect
   active `vmbr0` on `nic0`.

   ```bash
   op read 'op://barn/proxmox.pve-02.api.terraform/credential' |
     sed 's/^/Authorization: PVEAPIToken=/' |
     curl -fsS -H @- \
       'https://pve-02.home.cowshed.cc:8006/api2/json/nodes/pve-02/network?type=bridge' |
     python3 -c 'import json,sys; print([(b["iface"], b["active"], b.get("bridge_ports")) for b in json.load(sys.stdin)["data"]])'
   ```

## Templates and first guest

Run `barn-pve-templates pve-02` to prepare the
[pinned Debian templates](../../../config/proxmox/README.md), then check them
with the [template test](../template-test/README.md).

For `modules/proxmox-vm` and `modules/proxmox-lxc`, pass `node = local.node`,
`datastore = local.disk_datastore` and `bridge = "vmbr0"`. The modules' default
`local-zfs` is absent here. Take the template from
`module.globals.proxmox_templates`: `vm_id` for a VM, `lxc_file_id` for a
container. Pass `vendor_data_file_id` to a VM without its own user-data so it
gets the guest agent. Use `local.snippet_datastore` for cloud-init files.
Confirm tagged VLANs separately under
[#35](https://github.com/joenavetta/barn/issues/35).
