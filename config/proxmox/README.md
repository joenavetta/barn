# Proxmox templates

[`templates.json`](templates.json) pins the Debian VM and LXC templates for
both nodes. `bin/barn-pve-templates` builds from it, and Terraform reads it as
`module.globals.proxmox_templates`.

| Item | Where it lives on the node |
|------|----------------------------|
| VM template, `vm.vm_id` (9001) | Node's `disk_datastore`: `local-zfs` on pve-01, `local-lvm` on pve-02 |
| Debian cloud image | `/var/lib/vz/import/`, named by build |
| LXC template | `local:vztmpl/`, in `/var/lib/vz/template/cache/` |
| Guest agent vendor data | `local:snippets/vendor-qemu-agent.yaml` |

VM 9000 on pve-01 is an earlier unpinned template that `unifi` and `netbox`
were cloned from. The command leaves it alone.

## Prepare a node

This needs `jq` on the admin machine and root SSH to the node, whose host key
must already be trusted.

```bash
barn-pve-templates pve-01 --check   # report only
barn-pve-templates pve-01
```

Rerunning is safe. It skips what is already there. It stops with an error if
the VM ID belongs to something else, or if an existing file doesn't match its
pinned checksum. If a build fails, it removes only the VM it was creating. If
the connection drops mid-build, the next run may report an unfinished VM. Check
that VM and remove it by hand.

## Refresh the templates

1. VM image: pick a build from
   [cloud.debian.org](https://cloud.debian.org/images/cloud/trixie/). Take the
   `genericcloud-amd64` qcow2 checksum from that build's `SHA512SUMS`. Update
   `name`, `image_url` and `image_sha512`, and set `vm_id` to the next ID that
   is free on both nodes. Never reuse an ID.
2. LXC template: run `pveam update && pveam available --section system` on a
   node to find the newest file. Its checksum is the `sha512sum` in
   [aplinfo-pve-9.dat.gz](http://download.proxmox.com/images/aplinfo-pve-9.dat.gz).
   Update `file`, `url` and `sha512`.
3. Run `barn-pve-templates` for both nodes, then the
   [template test](../../terraform/stacks/template-test/README.md).

Existing guests don't change. Terraform uses a template only when it creates a
guest, and both guest modules ignore later template changes. Clones are full
copies, so an old template can be deleted by hand once no stack names its ID.
