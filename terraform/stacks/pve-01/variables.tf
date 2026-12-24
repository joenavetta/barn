variable "debian_template_vm_id" {
  description = "VMID of the Debian 13 cloud-init template that new VMs on pve-01 are cloned from. Existing VMs ignore changes"
  type        = number
  default     = 9000
}

variable "unifi_os_server_url" {
  description = "UniFi OS Server Linux x64 installer link from https://ui.com/download (Software > UniFi OS Server, copy link address)"
  type        = string

  validation {
    condition     = startswith(var.unifi_os_server_url, "https://fw-download.ubnt.com/")
    error_message = "Use the fw-download.ubnt.com link from ui.com/download."
  }
}

variable "unifi_os_server_sha256" {
  description = "SHA-256 of the installer, from the download page. Empty skips the check"
  type        = string
  default     = ""
}

variable "netbox_docker_version" {
  description = "netbox-docker release (git tag) to install, from https://github.com/netbox-community/netbox-docker/releases"
  type        = string
  default     = "5.1.2"
}

variable "netbox_image_tag" {
  description = "netboxcommunity/netbox image tag: v<NetBox version>-<netbox-docker version>"
  type        = string
  default     = "v4.7.7-5.1.2"
}
