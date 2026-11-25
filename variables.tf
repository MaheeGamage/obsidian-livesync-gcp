variable "project_id" {
  description = "Existing GCP project ID, with a billing account linked."
  type        = string
}

variable "region" {
  description = "Must be one of the Always Free regions: us-west1, us-central1, us-east1."
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-west1", "us-central1", "us-east1"], var.region)
    error_message = "The free e2-micro is only free in us-west1, us-central1 or us-east1."
  }
}

variable "zone" {
  description = "Zone inside the chosen region."
  type        = string
  default     = "us-central1-a"
}

variable "name" {
  description = "Prefix used for all resource names."
  type        = string
  default     = "livesync"
}

variable "data_disk_size_gb" {
  description = "Size of the separate data disk for CouchDB. Boot disk is 10 GB; keep the total at or under the free 30 GB."
  type        = number
  default     = 20

  validation {
    condition     = var.data_disk_size_gb >= 1 && var.data_disk_size_gb <= 20
    error_message = "Keep the data disk at 20 GB or less (10 GB boot + 20 GB data = 30 GB free)."
  }
}

variable "duckdns_subdomain" {
  description = "Your DuckDNS name without the .duckdns.org suffix (e.g. \"mahee-notes\")."
  type        = string
}

variable "duckdns_token" {
  description = "Your DuckDNS account token (shown on duckdns.org after login)."
  type        = string
  sensitive   = true
}

variable "acme_email" {
  description = "Optional email for Let's Encrypt expiry notices. Leave empty to skip."
  type        = string
  default     = ""
}

variable "couchdb_user" {
  description = "CouchDB admin user name that LiveSync will use."
  type        = string
  default     = "livesync-admin"
}

variable "couchdb_image" {
  description = "CouchDB container image."
  type        = string
  default     = "couchdb:3.5"
}

variable "caddy_image" {
  description = "Caddy container image."
  type        = string
  default     = "caddy:2"
}

variable "billing_account_id" {
  description = "Billing account ID (XXXXXX-XXXXXX-XXXXXX) for the budget alert. Leave empty to skip creating the budget."
  type        = string
  default     = ""
}

variable "budget_amount" {
  description = "Monthly budget in your billing account's currency. Alerts at 50% and 100%."
  type        = number
  default     = 1
}
