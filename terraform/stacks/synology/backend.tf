terraform {
  backend "gcs" {
    prefix = "stacks/synology"
  }
}
