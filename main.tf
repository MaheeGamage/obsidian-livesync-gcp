locals {
  domain       = "${var.duckdns_subdomain}.duckdns.org"
  network_tag  = "${var.name}-server"
  data_disk_id = "${var.name}-data" # appears as /dev/disk/by-id/google-<id> on the VM
}

data "google_project" "this" {
  project_id = var.project_id
}

# ---------------------------------------------------------------------------
# APIs
# ---------------------------------------------------------------------------

resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "iap" {
  service            = "iap.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "billingbudgets" {
  count              = var.billing_account_id == "" ? 0 : 1
  service            = "billingbudgets.googleapis.com"
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# Network: own VPC, only HTTP/HTTPS from the internet, SSH only through IAP
# ---------------------------------------------------------------------------

resource "google_compute_network" "vpc" {
  name                    = "${var.name}-vpc"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.compute]
}

resource "google_compute_subnetwork" "subnet" {
  name          = "${var.name}-subnet"
  network       = google_compute_network.vpc.id
  region        = var.region
  ip_cidr_range = "10.10.0.0/24"
}

resource "google_compute_firewall" "web" {
  name          = "${var.name}-allow-web"
  network       = google_compute_network.vpc.name
  direction     = "INGRESS"
  source_ranges = ["0.0.0.0/0"]
  target_tags   = [local.network_tag]

  # 80 is only used for the Let's Encrypt challenge and the redirect to HTTPS.
  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }
}

resource "google_compute_firewall" "iap_ssh" {
  name          = "${var.name}-allow-iap-ssh"
  network       = google_compute_network.vpc.name
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"] # Google's IAP TCP-forwarding range
  target_tags   = [local.network_tag]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# ---------------------------------------------------------------------------
# Secrets
# ---------------------------------------------------------------------------

resource "random_password" "couchdb" {
  length  = 40
  special = false # keeps it safe inside YAML, .env and URLs
}

# ---------------------------------------------------------------------------
# Data disk (kept separately so CouchDB data survives VM re-creation)
# ---------------------------------------------------------------------------

resource "google_compute_disk" "data" {
  name = local.data_disk_id
  type = "pd-standard" # Free tier covers standard persistent disk only
  zone = var.zone
  size = var.data_disk_size_gb

  depends_on = [google_project_service.compute]

  lifecycle {
    prevent_destroy = true
  }
}

# ---------------------------------------------------------------------------
# VM
# ---------------------------------------------------------------------------

resource "google_compute_instance" "vm" {
  name         = var.name
  machine_type = "e2-micro"
  zone         = var.zone
  tags         = [local.network_tag]

  allow_stopping_for_update = true

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-minimal-2404-lts-amd64"
      size  = 10
      type  = "pd-standard"
    }
  }

  attached_disk {
    source      = google_compute_disk.data.id
    device_name = local.data_disk_id
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id

    access_config {
      # Ephemeral IP (free). Standard tier: 200 GB/month free egress per region.
      network_tier = "STANDARD"
    }
  }

  # No service account: the VM needs no access to Google APIs.

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    user-data = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
      domain            = local.domain
      acme_email        = var.acme_email
      duckdns_subdomain = var.duckdns_subdomain
      duckdns_token     = var.duckdns_token
      couchdb_user      = var.couchdb_user
      couchdb_password  = random_password.couchdb.result
      couchdb_image     = var.couchdb_image
      caddy_image       = var.caddy_image
      data_device       = "/dev/disk/by-id/google-${local.data_disk_id}"
    })
  }

  # cloud-init only runs on the first boot, so a changed template would do
  # nothing on an existing VM. Re-create the VM explicitly when you change it:
  #   tofu apply -replace=google_compute_instance.vm
  lifecycle {
    ignore_changes = [metadata["user-data"]]
  }
}

# ---------------------------------------------------------------------------
# Budget alert (optional)
# ---------------------------------------------------------------------------

resource "google_billing_budget" "budget" {
  count           = var.billing_account_id == "" ? 0 : 1
  billing_account = var.billing_account_id
  display_name    = "${var.name}-budget"

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]
  }

  amount {
    specified_amount {
      units = tostring(var.budget_amount)
    }
  }

  threshold_rules {
    threshold_percent = 0.5
  }

  threshold_rules {
    threshold_percent = 1.0
  }

  depends_on = [google_project_service.billingbudgets]
}
