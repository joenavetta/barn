# Proxmox management certificates

Each standalone node maintains its own Let's Encrypt account, DNS plugin and
certificate. The [pve-01](pve-01-acme/) and [pve-02](pve-02-acme/) stacks
use separate state prefixes and share the [ACME module](../modules/proxmox-acme/).
Leave guest stacks on their Terraform API tokens. Proxmox requires a
`root@pam` login to administer ACME accounts.

## Routine plan

Use Terraform 1.11 or later and the barn vault. Start from the repository
root and choose one node. The example uses a subshell to limit the
lifetime of the credentials. The variables are ephemeral and the DNS
plugin uses a write-only argument. Do not enable tracing or put these
values in tfvars.

```bash
(
  set -eu
  . lib/shell/op-env.sh
  node=pve-02
  cd "terraform/stacks/$node-acme"
  terraform init -backend-config=../../backend.hcl
  terraform validate
  TF_VAR_root_password=$(op read "op://barn/proxmox.$node.login.root/password")
  TF_VAR_cloudflare_token=$(op read "op://barn/cloudflare.api.proxmox-acme/credential")
  export TF_VAR_root_password TF_VAR_cloudflare_token
  terraform plan
)
```

The default endpoint uses the node's DNS name on port 8006 with normal
TLS verification. SSH is unnecessary once the public certificate is live.
A routine plan should show no changes. If rotating the Cloudflare token,
update the barn item, increment `data_wo_version` in the shared module and
review a plan for each host before applying both plugin updates.

## First issuance

Check internal DNS, the SSH host key, outgoing HTTPS, and the zone
permissions for `cowshed.cc` (Zone Read and DNS Write). Confirm that the
subscriber agreement returned by `pvesh get /cluster/acme/tos` matches
the accepted URL in the module. Never silently accept a new agreement.

When a private CA is already trusted, plan and apply directly. Otherwise
use a temporary SSH forward from the admin Mac for this first operation.
For pve-02 run the following in a separate terminal. For pve-01 use
port 18061 and the matching hostname throughout.

```bash
ssh -NT -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=yes \
  -L 127.0.0.1:18062:127.0.0.1:8006 root@pve-02.home.cowshed.cc
```

Stop if the forward fails to bind. Verify the forwarded HTTPS endpoint
against the node's own CA before using credentials.

```bash
ssh -o StrictHostKeyChecking=yes root@pve-02.home.cowshed.cc \
  'cat /etc/pve/pve-root-ca.pem' > .terraform/pve-02-ca.pem &&
curl --fail --silent --show-error --cacert .terraform/pve-02-ca.pem \
  --resolve pve-02.home.cowshed.cc:18062:127.0.0.1 \
  https://pve-02.home.cowshed.cc:18062/ -o /dev/null
```

Run the CA check from the initialized certificate stack directory.
In the plan subshell, use `terraform plan -var=bootstrap_port=18062`
instead of the routine plan. The provider skips its own TLS check only
for the forwarded loopback URL. Expect exactly one account, one plugin,
and one certificate for the chosen hostname on a fresh host. After review
and authorization, run `terraform apply -var=bootstrap_port=18062` in the
same environment. Keep the tunnel open through the DNS propagation wait
and proxy reload. Close it, drop the bootstrap argument and repeat the
routine plan. Never save the bootstrap port in tfvars.

## Verification and recovery

- Check the direct HTTPS endpoint with `curl -fsS https://pve-02.home.cowshed.cc:8006/ -o /dev/null`
  and repeat for pve-01. Confirm the correct hostname, public issuer,
  expiry and a clean Terraform plan on each node.
- Proxmox renews through `pve-daily-update.timer`. On each host check
  `systemctl is-enabled pve-daily-update.timer` and
  `systemctl list-timers pve-daily-update.timer`. Inspect the daily update
  service journal and ACME task history if renewal fails.
- If ordering fails, check the account, plugin, node domain and certificate
  in Proxmox before retrying. Check DNS delegation and token permissions.
  Keep working accounts and plugins. Compare the current objects to the
  new plan and import any existing unmanaged resources before retrying.
  If an order succeeded but the proxy reloaded during apply, verify the
  served certificate before ordering again. Avoid repeated orders or
  forced renewal. Use the verified tunnel again if the endpoint still
  serves a private certificate.
