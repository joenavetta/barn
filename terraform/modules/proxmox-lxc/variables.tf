variable "name" {
  description = "Hostname"
  type        = string
}

variable "node" {
  description = "Proxmox node name, e.g. pve-01"
  type        = string
}

variable "vm_id" {
  type    = number
  default = null
}

variable "template_file_id" {
  description = "LXC template, e.g. module.globals.proxmox_templates.lxc_file_id. Only used at creation; later changes are ignored"
  type        = string
}

variable "cores" {
  type    = number
  default = 1
}

variable "memory_mb" {
  type    = number
  default = 512
}

variable "swap_mb" {
  type    = number
  default = 0
}

variable "disk_gb" {
  type    = number
  default = 8
}

variable "datastore" {
  type    = string
  default = "local-zfs"
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_id" {
  type    = number
  default = null
}

variable "ipv4_cidr" {
  description = "Static address in CIDR form, or \"dhcp\""
  type        = string
  default     = "dhcp"
}

variable "ipv4_gateway" {
  type    = string
  default = null
}

variable "ssh_public_keys" {
  description = "Keys for root. Only used at creation; later changes are ignored, so rotate keys inside the container"
  type        = list(string)
  default     = []
}

variable "tags" {
  type    = list(string)
  default = []
}

variable "description" {
  type    = string
  default = null
}

variable "on_boot" {
  description = "Start the container when the node boots"
  type        = bool
  default     = true
}

variable "dns_servers" {
  description = "Resolvers; empty uses the node's"
  type        = list(string)
  default     = []
}

variable "dns_domain" {
  description = "Search domain set with dns_servers"
  type        = string
  default     = null
}
