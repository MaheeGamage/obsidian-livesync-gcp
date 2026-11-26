# CLAUDE.md

OpenTofu project that deploys a CouchDB server for the Obsidian **Self-hosted LiveSync**
plugin on GCP's Always Free tier. Public endpoint is a DuckDNS name with Let's Encrypt
TLS via Caddy. See README.md for the user-facing guide.

## Layout

- `versions.tf` – OpenTofu/provider versions, google provider config (`user_project_override` is needed for the Billing Budgets API with user ADC).
- `variables.tf` – inputs; region/disk validations enforce free-tier limits.
- `main.tf` – APIs, VPC + firewall, data disk, VM, optional budget.
- `outputs.tf` – URL, credentials (sensitive), SSH / tunnel commands.
- `backend.tf.example` – optional GCS remote state. Users copy it to `backend.tf`, which git ignores (the bucket name is per user). The bucket is created by hand with `gcloud`, not by tofu (see README "Remote state").
- `templates/cloud-init.yaml.tftpl` – everything that runs on the VM: swap, data-disk mount, DuckDNS timer, CouchDB `local.ini` for LiveSync, Caddyfile, docker-compose, bootstrap script.

## Commands

```bash
tofu fmt -recursive      # format
tofu init                # first time / provider changes
tofu validate
tofu plan                # always review before apply
tofu apply               # only when the user asks
```

Never run `tofu apply`, `tofu destroy` or `-replace` without explicit user approval —
they change real cloud resources.

## Hard constraints (free tier)

Changes must keep the deployment at zero cost:

- VM: `e2-micro` only, region `us-west1` / `us-central1` / `us-east1`.
- Disks: `pd-standard` only, boot (10 GB) + data together ≤ 30 GB.
- Network tier `STANDARD` (200 GB/month free egress per region). No reserved static IP.
- No snapshots, load balancers, Cloud NAT, or other paid services unless the user explicitly accepts the cost.

## Things to know before editing

- **Template escaping:** `cloud-init.yaml.tftpl` is rendered with `templatefile()`. Literal shell `${VAR}` must be written as `$${VAR}`; `%{ }` is a template directive.
- **cloud-init runs once.** `metadata["user-data"]` is in `ignore_changes`, so template edits do nothing to an existing VM. Apply them with `tofu apply -replace=google_compute_instance.vm` (data disk is kept and not reformatted: `fs_setup` uses `overwrite: false`).
- **Data disk** has `prevent_destroy = true` on purpose. Don't remove it unless the user asks to delete their data.
- **CouchDB settings** in `livesync.ini` follow the LiveSync docs (`single_node`, `require_valid_user`, CORS origins `app://obsidian.md,capacitor://localhost,http://localhost`, large request/document sizes). Check the upstream repo before changing them: https://github.com/vrtmrz/obsidian-livesync
- **Security model:** only Caddy is public (80/443); CouchDB binds to `127.0.0.1`; `/_utils` is blocked in Caddy; SSH only via IAP + OS Login; the VM has no service account. Keep it that way.
- **Secrets** (CouchDB password, DuckDNS token) end up in state and instance metadata. Never commit `*.tfstate` or `terraform.tfvars`.

## Validating changes without deploying

- `tofu fmt -check && tofu validate`
- To check the rendered cloud-init: `tofu console` → `templatefile("templates/cloud-init.yaml.tftpl", {...})`, then parse the output as YAML.

## Possible next steps (not built yet)

- Nightly CouchDB backup to a free-tier Cloud Storage bucket (5 GB, US regions).
- Vault cleanup / archiving process.
