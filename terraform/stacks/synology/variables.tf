variable "packages" {
  description = <<-EOT
    Package Center IDs of the packages Terraform keeps installed, mapped to
    whether each should be running. Existing packages are imported, not
    reinstalled. The ID is the package's folder name in /var/packages on the
    NAS, e.g. HyperBackup or SurveillanceStation.
  EOT
  type        = map(bool)
  default = {
    HyperBackup         = true
    SurveillanceStation = true
  }
}
