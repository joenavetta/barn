resource "proxmox_virtual_environment_container" "this" {
  description   = var.description
  node_name     = var.node
  vm_id         = var.vm_id
  tags          = var.tags
  start_on_boot = var.on_boot
  unprivileged  = true

  # Current Debian releases need nesting for systemd's own sandboxing.
  features {
    nesting = true
  }

  operating_system {
    template_file_id = var.template_file_id
    type             = "debian"
  }

  cpu {
    cores = var.cores
  }

  memory {
    dedicated = var.memory_mb
    swap      = var.swap_mb
  }

  disk {
    datastore_id = var.datastore
    size         = var.disk_gb
  }

  network_interface {
    name    = "eth0"
    bridge  = var.bridge
    vlan_id = var.vlan_id
  }

  initialization {
    hostname = var.name

    dynamic "dns" {
      for_each = length(var.dns_servers) > 0 ? [1] : []
      content {
        domain  = var.dns_domain
        servers = var.dns_servers
      }
    }

    ip_config {
      ipv4 {
        address = var.ipv4_cidr
        gateway = var.ipv4_cidr == "dhcp" ? null : var.ipv4_gateway
      }
    }

    user_account {
      keys = var.ssh_public_keys
    }
  }

  wait_for_ip {
    ipv4 = true
  }

  # Proxmox applies the template and SSH keys only at creation, and the
  # provider replaces the container when either changes. Template refreshes and
  # key rotation must not destroy existing containers.
  lifecycle {
    ignore_changes = [
      operating_system[0].template_file_id,
      initialization[0].user_account,
    ]
  }
}
