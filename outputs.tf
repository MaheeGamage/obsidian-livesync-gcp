output "livesync_url" {
  description = "Server URI to enter in Self-hosted LiveSync."
  value       = "https://${local.domain}"
}

output "couchdb_user" {
  value = var.couchdb_user
}

output "couchdb_password" {
  description = "Read with: tofu output -raw couchdb_password"
  value       = random_password.couchdb.result
  sensitive   = true
}

output "external_ip" {
  description = "Current ephemeral IP (DuckDNS is updated automatically from the VM)."
  value       = google_compute_instance.vm.network_interface[0].access_config[0].nat_ip
}

output "ssh_command" {
  value = "gcloud compute ssh ${google_compute_instance.vm.name} --zone ${var.zone} --project ${var.project_id} --tunnel-through-iap"
}

output "couchdb_admin_ui_tunnel" {
  description = "Opens Fauxton (CouchDB admin UI) at http://localhost:5984/_utils through SSH. It is blocked on the public URL."
  value       = "gcloud compute ssh ${google_compute_instance.vm.name} --zone ${var.zone} --project ${var.project_id} --tunnel-through-iap -- -N -L 5984:127.0.0.1:5984"
}
