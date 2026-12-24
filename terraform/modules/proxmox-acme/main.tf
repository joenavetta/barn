terraform {
  required_version = ">= 1.11"
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = ">= 0.123.1"
    }
  }
}

variable "node" {
  type = string
}

variable "domain" {
  type = string
}

variable "cloudflare_token" {
  type      = string
  ephemeral = true
  sensitive = true
  nullable  = false

  validation {
    condition     = length(trimspace(var.cloudflare_token)) > 0
    error_message = "Provide the Proxmox DNS credential from the barn vault."
  }
}

# Each standalone host has its own ACME store and renewal timer.
resource "proxmox_acme_account" "barn" {
  name      = "barn"
  contact   = "admin@cowshed.cc"
  directory = "https://acme-v02.api.letsencrypt.org/directory"
  tos       = "https://letsencrypt.org/documents/LE-SA-v1.8-July-06-2026.pdf"

  lifecycle {
    prevent_destroy = true
  }
}

resource "proxmox_acme_dns_plugin" "cloudflare" {
  plugin           = "barn-cloudflare"
  api              = "cf"
  validation_delay = 120
  data_wo          = { CF_Token = var.cloudflare_token }
  # Increment after rotating cloudflare.api.proxmox-acme and plan both stacks.
  data_wo_version = 1

  lifecycle {
    prevent_destroy = true
  }
}

resource "proxmox_acme_certificate" "management" {
  node_name = var.node
  account   = proxmox_acme_account.barn.name
  domains = [{
    domain = "${var.node}.${var.domain}"
    plugin = proxmox_acme_dns_plugin.cloudflare.plugin
  }]

  # The node handles renewal. Never force a new order on routine applies.
  lifecycle {
    prevent_destroy = true
  }
}
