output "vm_id" {
  value = proxmox_virtual_environment_container.this.vm_id
}

output "ipv4_addresses" {
  description = "First IPv4 address per interface"
  value       = proxmox_virtual_environment_container.this.ipv4
}
