variable "tenancy_ocid" {
  description = "Your tenancy OCID (Profile menu > Tenancy). Also used as the compartment unless you set one."
  type        = string

  validation {
    condition     = startswith(var.tenancy_ocid, "ocid1.tenancy.") && !strcontains(var.tenancy_ocid, "replace-me")
    error_message = "Use your tenancy OCID from Profile > Tenancy. It starts with ocid1.tenancy (not ocid1.user)."
  }
}

variable "compartment_ocid" {
  description = "Compartment to create everything in. Empty means the tenancy's root compartment."
  type        = string
  default     = ""
}

variable "region" {
  description = "Your home region, for example ap-mumbai-1 or ap-hyderabad-1. Always Free servers must be in it."
  type        = string
}

variable "oci_profile" {
  description = "Profile name in ~/.oci/config."
  type        = string
  default     = "DEFAULT"
}

variable "ssh_public_key_path" {
  description = "Public half of the SSH key you will log in with."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "admin_cidr" {
  description = "Only this address range may SSH in. Use your own IP with /32, e.g. 203.0.113.7/32."
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "Set admin_cidr to your own IP range, not the whole internet."
  }
}

variable "availability_domain_index" {
  description = "Which availability domain to try (0, 1 or 2). Change it if Oracle says it is out of capacity."
  type        = number
  default     = 0
}

variable "shape" {
  description = <<-EOT
    Server type. VM.Standard.A1.Flex is the Always Free Arm server. VM.Standard.E5.Flex and
    VM.Standard.E4.Flex are paid AMD servers: use one only while your Free Trial credits last, because
    Oracle deletes paid servers when the trial ends. Changing this rebuilds the server (new IP).
  EOT
  type        = string
  default     = "VM.Standard.A1.Flex"

  validation {
    condition     = contains(["VM.Standard.A1.Flex", "VM.Standard.E5.Flex", "VM.Standard.E4.Flex"], var.shape)
    error_message = "Use VM.Standard.A1.Flex (Always Free), or VM.Standard.E5.Flex or VM.Standard.E4.Flex (trial credits)."
  }
}

variable "ocpus" {
  description = "Cores. The Always Free Arm allowance is 2 in total (since June 2026); more is billed. Also capped at 2 on the paid shapes, to keep credit use small."
  type        = number
  default     = 2

  validation {
    condition     = var.ocpus >= 1 && var.ocpus <= 2
    error_message = "Keep this at 2 or less to stay inside Oracle's Always Free allowance."
  }
}

variable "memory_gb" {
  description = "Memory. The Always Free allowance is 12 GB in total (since June 2026); more is billed."
  type        = number
  default     = 12

  validation {
    condition     = var.memory_gb >= 6 && var.memory_gb <= 12
    error_message = "Keep this between 6 and 12 GB to stay inside Oracle's Always Free allowance."
  }
}

variable "boot_volume_gb" {
  description = "Disk size. The Always Free allowance is 200 GB of block storage in total."
  type        = number
  default     = 100

  validation {
    condition     = var.boot_volume_gb >= 50 && var.boot_volume_gb <= 200
    error_message = "Oracle needs at least 50 GB, and Always Free covers 200 GB in total."
  }
}

variable "k3s_channel" {
  description = "k3s release channel installed on first boot."
  type        = string
  default     = "stable"
}
