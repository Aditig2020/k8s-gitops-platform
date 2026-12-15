terraform {
  required_version = ">= 1.6"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6.0, < 9.0"
    }
  }
}

# Signs in with the API key in ~/.oci/config (see docs/go-live-oracle.md). No keys live in this repo.
provider "oci" {
  region              = var.region
  config_file_profile = var.oci_profile
}
