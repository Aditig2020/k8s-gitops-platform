locals {
  compartment = var.compartment_ocid != "" ? var.compartment_ocid : var.tenancy_ocid
  name        = "saveaahar"

  # Oracle returns nothing (not an error) when the region isn't one your account uses, or the
  # tenancy OCID is wrong. These lists are empty then, and the checks on the server below explain why.
  ad_names  = try([for ad in data.oci_identity_availability_domains.ads.availability_domains : ad.name], [])
  image_ids = try([for img in data.oci_core_images.ubuntu.images : img.id], [])
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = var.tenancy_ocid
}

# Newest Ubuntu 24.04 image that runs on the chosen shape (Arm for A1, x86 for E4 and E5).
data "oci_core_images" "ubuntu" {
  compartment_id           = local.compartment
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = var.shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_vcn" "main" {
  compartment_id = local.compartment
  cidr_blocks    = ["10.0.0.0/16"]
  display_name   = "${local.name}-vcn"
  dns_label      = local.name
}

resource "oci_core_internet_gateway" "main" {
  compartment_id = local.compartment
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${local.name}-igw"
}

resource "oci_core_route_table" "public" {
  compartment_id = local.compartment
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${local.name}-public"

  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_internet_gateway.main.id
  }
}

# Only web traffic is open to everyone. SSH is limited to your IP, and the Kubernetes API is not
# open at all: you reach it through an SSH tunnel.
resource "oci_core_security_list" "public" {
  compartment_id = local.compartment
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${local.name}-public"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  ingress_security_rules {
    description = "SSH from your IP only"
    protocol    = "6"
    source      = var.admin_cidr
    tcp_options {
      min = 22
      max = 22
    }
  }

  ingress_security_rules {
    description = "HTTP (Let's Encrypt checks and the redirect to HTTPS)"
    protocol    = "6"
    source      = "0.0.0.0/0"
    tcp_options {
      min = 80
      max = 80
    }
  }

  ingress_security_rules {
    description = "HTTPS"
    protocol    = "6"
    source      = "0.0.0.0/0"
    tcp_options {
      min = 443
      max = 443
    }
  }
}

resource "oci_core_subnet" "public" {
  compartment_id    = local.compartment
  vcn_id            = oci_core_vcn.main.id
  cidr_block        = "10.0.1.0/24"
  display_name      = "${local.name}-public"
  dns_label         = "public"
  route_table_id    = oci_core_route_table.public.id
  security_list_ids = [oci_core_security_list.public.id]
}

# Arm and x86 servers need different images, and the image is otherwise never changed (see below).
# So a change of shape rebuilds the server instead of trying to resize it in place.
resource "terraform_data" "shape" {
  input = var.shape
}

resource "oci_core_instance" "k3s" {
  compartment_id      = local.compartment
  availability_domain = try(local.ad_names[var.availability_domain_index], "")
  display_name        = "${local.name}-k3s"
  shape               = var.shape

  shape_config {
    ocpus         = var.ocpus
    memory_in_gbs = var.memory_gb
  }

  source_details {
    source_type             = "image"
    source_id               = try(local.image_ids[0], "")
    boot_volume_size_in_gbs = var.boot_volume_gb
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.public.id
    assign_public_ip = true
    hostname_label   = "k3s"
  }

  metadata = {
    ssh_authorized_keys = file(pathexpand(var.ssh_public_key_path))
    user_data           = base64encode(templatefile("${path.module}/cloud-init.yaml", { k3s_channel = var.k3s_channel }))
  }

  # A new image or first-boot script must not quietly rebuild the server and wipe its data.
  lifecycle {
    ignore_changes       = [source_details[0].source_id, metadata["user_data"]]
    replace_triggered_by = [terraform_data.shape]

    precondition {
      condition     = length(local.ad_names) > 0
      error_message = "Oracle returned no availability domains. Set region in terraform.tfvars to your home region (Profile > Tenancy shows it) and check that tenancy_ocid starts with ocid1.tenancy."
    }
    precondition {
      condition     = length(local.ad_names) > var.availability_domain_index
      error_message = "availability_domain_index is higher than the number of availability domains in this region. Use 0."
    }
    precondition {
      condition     = length(local.image_ids) > 0
      error_message = "Oracle returned no Ubuntu 24.04 image for this shape. Check that region in terraform.tfvars is your home region."
    }
  }
}
