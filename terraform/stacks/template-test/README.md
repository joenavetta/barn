# template-test

Throwaway guests that check the [pinned templates](../../../config/proxmox/README.md):
one VM (ID 9901) and one LXC (ID 9902) on each node. State prefix
`stacks/template-test`. The stack declares only these four guests, so
destroying it doesn't touch real ones.

Run `barn-pve-templates` for both nodes first. Then, from this folder:

```bash
. ../../../lib/shell/op-env.sh
terraform init -backend-config=../../backend.hcl
terraform apply
terraform output addresses
```

The guests use DHCP on Management. The containers' addresses are known when the
apply ends. The VMs report theirs through the guest agent, which cloud-init
installs on first boot, so the apply waits for it.

Check SSH with the key in `module.globals.ssh_public_keys`, as `debian` on the
VMs and `root` on the containers. New guests have new host keys.

```bash
ssh debian@<vm address> 'cloud-init status --wait; systemctl is-active qemu-guest-agent; getent hosts deb.debian.org'
ssh root@<lxc address> 'systemctl is-system-running; getent hosts deb.debian.org'
```

Run `barn-pve-templates` again with the guests up. It should report everything
as `ok`, and `terraform plan` here and in `pve-01` should show no changes.

## Clean up

```bash
terraform destroy
```

Expect exactly four resources to be destroyed. The templates stay.

## Tagged VLANs

For [#35](https://github.com/joenavetta/barn/issues/35), set the VLAN and, if
needed, the bridge. On pve-01, `vmbr0` runs over `nic0` to switch-01 port 23,
which carries untagged Management only. A tagged test there needs a bridge on
the trunk instead.

```bash
terraform apply -var vlan_id=30 -var 'bridges={"pve-01"="<trunk bridge>","pve-02"="vmbr0"}'
```

Destroy with the same variables.
