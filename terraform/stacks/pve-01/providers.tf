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

data "onepassword_item" "proxmox" {
  vault = module.globals.onepassword.vault
  title = module.globals.onepassword.items.proxmox_pve_01
}

provider "proxmox" {
  endpoint  = module.globals.proxmox_nodes[local.node].endpoint
  api_token = data.onepassword_item.proxmox.credential
  insecure  = false

  # Snippet uploads (cloud-init user-data) go over SSH. With an API token the
  # provider can't infer the SSH user, so it must be set.
  ssh {
    agent    = true
    username = "root"
  }
}
