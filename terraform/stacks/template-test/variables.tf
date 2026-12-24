variable "vlan_id" {
  description = "VLAN tag for every test guest; null is the bridge's untagged network (Management)"
  type        = number
  default     = null
}

variable "bridges" {
  description = "Bridge per node. For a tagged test, choose one whose uplink carries that VLAN"
  type        = object({ pve-01 = string, pve-02 = string })
  default     = { pve-01 = "vmbr0", pve-02 = "vmbr0" }
}
