terraform {
  required_version = ">= 1.7" # import blocks with for_each
  required_providers {
    synology = {
      source  = "synology-community/synology"
      version = "~> 0.6.11"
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

# Dedicated DSM user "terraform" in the administrators group (the Package
# Center API is admin-only), stored as a Login: username + password.
data "onepassword_item" "synology" {
  vault = module.globals.onepassword.vault
  title = module.globals.onepassword.items.synology
}

provider "synology" {
  host     = "https://${module.globals.hosts.synology}:5001"
  user     = data.onepassword_item.synology.username
  password = data.onepassword_item.synology.password
  # DSM's self-signed cert until a home.cowshed.cc cert is installed.
  skip_cert_check = true
}
