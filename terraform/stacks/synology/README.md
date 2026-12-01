# synology

DSM on the DS420+ (`synology`, https://10.42.1.10:5001) via
[`synology-community/synology`](https://registry.terraform.io/providers/synology-community/synology/latest).

## What the provider can and can't manage

As of v0.6.11 the provider has resources for packages, scheduled and
triggered tasks, folders and files inside a share (File Station), Container
Manager projects and networks, and Virtual Machine Manager guests. It has
**no** resources for:

- shared folders, quotas and shared folder permissions
- users, groups and their permissions
- storage pools, volumes, scrubs and S.M.A.R.T. schedules
- Hyper Backup tasks and Surveillance Station settings
- Control Panel settings (network, DNS, NTP, notifications, SSH, firewall,
  certificates, file services)

There is a generic `synology_api` resource that calls any DSM API method, but
it only calls on create (or destroy) and never reads back, so it can't detect
drift or tell Terraform that something already exists. It isn't used here.

So this stack only keeps packages installed and running. Set the rest up in
DSM and keep a configuration backup (Control Panel > Update & Restore >
Configuration Backup) of each finished state.

## Setup

1. In DSM, create a user `terraform` in the `administrators` group (the
   Package Center API is admin-only). Give it No Access to every shared
   folder, deny it every application except DSM, and leave 2-Step
   Verification off for this account (or put its TOTP secret in the item and
   set `SYNOLOGY_OTP_SECRET`).
2. Store it in 1Password as `terraform.synology.default`, a Login with
   `username` and `password`.
3. Check the package IDs in `var.packages` against the NAS: they are the
   folder names under `/var/packages` (`ls /var/packages` over SSH).

## First plan (read-only)

```
terraform init -backend-config=../../backend.hcl
terraform plan
```

The plan should only import the packages in `var.packages` and print the
`network` output. It must show **0 to add, 0 to change, 0 to destroy**. If a
package shows a change to `run`, set its value in `var.packages` to match the
NAS. Don't apply until the plan is clean. `prevent_destroy` makes any plan
that would uninstall a package fail.
