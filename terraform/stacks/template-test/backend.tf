terraform {
  backend "gcs" {
    prefix = "stacks/template-test"
  }
}
