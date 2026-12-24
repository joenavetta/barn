terraform {
  required_version = ">= 1.5"
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.70"
    }
    onepassword = {
      source  = "1Password/onepassword"
      version = "~> 2.1"
    }
  }
}

module "globals" {
  source = "../../modules/globals"
}

# Credentials come from the environment: OP_SERVICE_ACCOUNT_TOKEN (read-only
# service account) or OP_ACCOUNT (desktop app, Touch ID), never both. Source
# lib/shell/op-env.sh in your shell to set one.
provider "onepassword" {}

data "onepassword_item" "pve_01" {
  vault = module.globals.onepassword.vault
  title = module.globals.onepassword.items.proxmox_pve_01
}

data "onepassword_item" "pve_02" {
  vault = module.globals.onepassword.vault
  title = module.globals.onepassword.items.proxmox_pve_02
}

# No ssh block: this stack uploads nothing. The guest-agent snippet is put on
# each node by bin/barn-pve-templates.
provider "proxmox" {
  alias     = "pve_01"
  endpoint  = module.globals.proxmox_nodes["pve-01"].endpoint
  api_token = data.onepassword_item.pve_01.credential
  insecure  = false
}

provider "proxmox" {
  alias     = "pve_02"
  endpoint  = module.globals.proxmox_nodes["pve-02"].endpoint
  api_token = data.onepassword_item.pve_02.credential
  insecure  = false
}
