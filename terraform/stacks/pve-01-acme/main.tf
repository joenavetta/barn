terraform {
  required_version = ">= 1.11"
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.123.1"
    }
  }
}

module "globals" {
  source = "../../modules/globals"
}

locals {
  node = "pve-01"
}

variable "bootstrap_port" {
  description = "Temporary local port forwarded over verified SSH to this node's private HTTPS endpoint."
  type        = number
  default     = null

  validation {
    condition     = var.bootstrap_port == null ? true : var.bootstrap_port == 18061
    error_message = "Use the documented SSH port 18061 for pve-01 or leave bootstrap_port unset."
  }
}

variable "root_password" {
  type      = string
  sensitive = true
  ephemeral = true
  nullable  = false

  validation {
    condition     = length(var.root_password) > 0
    error_message = "Supply the node's root login from barn."
  }
}

variable "cloudflare_token" {
  type      = string
  sensitive = true
  ephemeral = true
  nullable  = false
}

# Proxmox restricts ACME account management to root@pam. Guest stacks
# retain their own API tokens. Bootstrap is confined to an SSH tunnel.
provider "proxmox" {
  endpoint = var.bootstrap_port == null ? module.globals.proxmox_nodes[local.node].endpoint : "https://127.0.0.1:${var.bootstrap_port}/"
  insecure = var.bootstrap_port != null
  username = "root@pam"
  password = var.root_password
}

data "proxmox_virtual_environment_node" "host" {
  node_name = local.node

  lifecycle {
    postcondition {
      condition     = self.id == local.node
      error_message = "Check the Proxmox endpoint before issuing a certificate."
    }
  }
}

module "acme" {
  source           = "../../modules/proxmox-acme"
  node             = data.proxmox_virtual_environment_node.host.id
  domain           = module.globals.internal_domain
  cloudflare_token = var.cloudflare_token
}
