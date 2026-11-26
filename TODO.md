# Next steps

## 1. Check that the system is robust and has safety nets

- [ ] Backups: nightly CouchDB backup to a free-tier GCS bucket. Test a restore.
- [ ] What happens when the VM restarts, the IP changes, or the certificate renewal fails?
- [ ] Monitoring: alert when the server is down or the data disk is almost full.
- [x] Budget alert: `billing_account_id` set, service account has `roles/billing.costsManager`.

## 2. Make the repo easier for anyone to use

Problems found during the first setup:

- [x] The Cloud Resource Manager API must be turned on by hand before `tofu plan`. (README Prerequisites)
- [x] A new service account grant can take a few minutes to work. (README OpenTofu credentials)
- [ ] The project needs an open billing account, or the Compute API does not turn on.
- [ ] The DuckDNS subdomain must exist in DuckDNS first. A wrong token or name fails silently (`KO` in the VM log).
- [ ] "Connect Obsidian" in the README is easy to misread: commands got pasted as values, and the Setup URI dialog was used on the first device.
- [ ] The plugin UI changed (saved connections, ➕ button). Update the steps and the screenshots.
- [ ] Explain the first-boot time (about 8 minutes) and how to check that it finished.
- [ ] Explain how to connect more devices with a Setup URI.
- [ ] Explain what to copy to work from another computer (`terraform.tfvars`, `backend.tf`).
- [ ] Rotating the DuckDNS token needs a manual edit on the VM (`tofu apply` does not push it). Ubuntu Minimal has no text editor.
