# pve-02

This stack checks the standalone OptiPlex 7070 before managing guests.
The GCS state prefix is `stacks/pve-02`. A plan reads the node and fails if
the disk or snippet datastore is disabled, inactive or missing the required
content type. No guests or templates are declared here yet.

## Plan from the admin Mac

Use a network with access to Management. Start in the repository root with
the SSH agent unlocked and the [backend](../../README.md#state) configured.

```bash
. lib/shell/op-env.sh
cd terraform/stacks/pve-02
terraform init -backend-config=../../backend.hcl
terraform validate
terraform plan
```

Until [#31](https://github.com/joenavetta/barn/issues/31), the Mac may reject
the Proxmox private CA. On the trusted admin network, first verify the
hostname and certificate against the public CA fetched over authenticated
SSH. If the CA check fails, stop. The last command skips the provider's
own TLS verification for that plan only. The separate check cannot protect
the subsequent request against interception. Keep verification enabled
by default and remove the exception once the trusted certificate is live.

```bash
host=pve-02.home.cowshed.cc
ssh -o BatchMode=yes -o StrictHostKeyChecking=yes "root@$host" \
  'cat /etc/pve/pve-root-ca.pem' > .terraform/pve-02-ca.pem &&
curl -fsS --cacert .terraform/pve-02-ca.pem "https://$host:8006/" -o /dev/null &&
PROXMOX_VE_INSECURE=true terraform plan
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
   To check the actual token's bridge access from this stack, use the
   authenticated CA file above while the host uses the Proxmox CA.
   After #31, omit the `--cacert` option. Expect active `vmbr0` on `nic0`.

   ```bash
   op read 'op://barn/proxmox.pve-02.api.terraform/credential' |
     sed 's/^/Authorization: PVEAPIToken=/' |
     curl -fsS --cacert .terraform/pve-02-ca.pem -H @- \
       'https://pve-02.home.cowshed.cc:8006/api2/json/nodes/pve-02/network?type=bridge' |
     python3 -c 'import json,sys; print([(b["iface"], b["active"], b.get("bridge_ports")) for b in json.load(sys.stdin)["data"]])'
   ```

## First guest

[Issue #37](https://github.com/joenavetta/barn/issues/37) covers templates
and a guest boot test. For `modules/proxmox-vm`, pass
`node = local.node`, `datastore = local.disk_datastore` and
`bridge = "vmbr0"`. The module's default `local-zfs` is absent here. Use
`local.snippet_datastore` for cloud-init files. The template builder also
needs explicit `local-lvm vmbr0` arguments after the image URL. Confirm
tagged VLANs separately under [#35](https://github.com/joenavetta/barn/issues/35).
