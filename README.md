# Obsidian Self-hosted LiveSync on GCP Free Tier

OpenTofu project that runs a CouchDB server for the
[Self-hosted LiveSync](https://github.com/vrtmrz/obsidian-livesync) plugin on Google
Cloud's Always Free resources, with a free DuckDNS name and a Let's Encrypt certificate.

```
Obsidian (desktop / phone)
        │  https://<name>.duckdns.org
        ▼
GCP e2-micro (us-central1) ── firewall: 80/443 public, 22 only via IAP
   ├─ Caddy    → TLS (Let's Encrypt), blocks /_utils, proxies to CouchDB
   ├─ CouchDB  → listens on 127.0.0.1 only, LiveSync settings pre-applied
   └─ duckdns-update.timer → keeps the DuckDNS name on the VM's current IP
Data disk (20 GB, separate) → CouchDB data + certificates, survives VM re-creation
```

## What gets created

| Resource | Setting | Why it stays free |
|---|---|---|
| VM | `e2-micro`, Ubuntu 24.04 Minimal, no service account | Always Free: 1 e2-micro in us-west1 / us-central1 / us-east1 |
| Disks | 10 GB boot + 20 GB data, `pd-standard` | Always Free: 30 GB standard persistent disk |
| IP | Ephemeral, **Standard** network tier | No charge for the free-tier VM's IP; Standard tier gives 200 GB/month free egress per region |
| VPC + firewall | Own VPC, only TCP 80/443 public, SSH only from IAP | Free |
| Budget alert (optional) | 50 % and 100 % of `budget_amount` | Free |

The VM also gets 1 GB swap, automatic security updates (with a nightly reboot when
needed) and Docker log rotation.

## Prerequisites

1. **GCP project** with a billing account linked (a payment method is required even for Always Free).
2. **OpenTofu ≥ 1.6** and the **gcloud CLI**, logged in:
   ```bash
   gcloud auth login
   ```
3. **Cloud Resource Manager API** turned on. OpenTofu reads the project through this
   API before it can turn on any other API, so you must turn it on once by hand:
   ```bash
   gcloud services enable cloudresourcemanager.googleapis.com --project <your-project-id>
   ```
4. **Credentials for OpenTofu.** Pick one option (see [OpenTofu credentials](#opentofu-credentials)).
5. **DuckDNS**: log in at <https://www.duckdns.org>, add a subdomain (e.g. `mahee-notes`),
   copy your token. The IP it shows doesn't matter — the VM updates it.

## OpenTofu credentials

OpenTofu uses your Application Default Credentials (ADC). Pick one option.

### Option A: your own user account (simplest)

```bash
gcloud auth application-default login
```

OpenTofu gets all the permissions of your user, usually Owner of the project.

### Option B: a service account with fewer permissions (recommended)

OpenTofu impersonates a service account that has only the roles this project needs.
Your user keeps its own access, but `tofu` cannot do more than the service account can.

```bash
PROJECT=<your-project-id>
SA=tofu-livesync@$PROJECT.iam.gserviceaccount.com

# 1. Create the service account
gcloud iam service-accounts create tofu-livesync --project $PROJECT \
  --display-name "OpenTofu for LiveSync"

# 2. Give it only what this project needs
for ROLE in roles/compute.admin roles/serviceusage.serviceUsageAdmin roles/browser; do
  gcloud projects add-iam-policy-binding $PROJECT \
    --member "serviceAccount:$SA" --role $ROLE
done

# 3. Allow your user to impersonate it (only this one service account)
gcloud iam service-accounts add-iam-policy-binding $SA --project $PROJECT \
  --member "user:<your-email>" --role roles/iam.serviceAccountTokenCreator

# 4. Make ADC impersonate it
gcloud auth application-default login --impersonate-service-account $SA
```

Notes:

- Step 3 can take a few minutes to apply. Until then, `tofu plan` fails with
  `Permission 'iam.serviceAccounts.getAccessToken' denied`. Wait and try again.
- The project Owner role does not include impersonation. You need step 3 even as Owner.
- If you set `billing_account_id` (budget alert), the service account also needs
  `roles/billing.costsManager` on the billing account.

## Deploy

```bash
cp terraform.tfvars.example terraform.tfvars   # fill in project, DuckDNS, (optional) billing
tofu init
tofu plan
tofu apply
```

The first boot takes about 3–5 minutes (package updates, Docker install, image pulls,
certificate). Check progress:

```bash
$(tofu output -raw ssh_command)
sudo tail -f /var/log/cloud-init-output.log          # wait for "bootstrap finished"
sudo docker compose -f /opt/livesync/docker-compose.yml ps
```

Then test from your laptop:

```bash
curl -u "$(tofu output -raw couchdb_user):$(tofu output -raw couchdb_password)" \
  "$(tofu output -raw livesync_url)/_up"
# {"status":"ok",...}
```

## Remote state (optional)

By default, OpenTofu keeps its state in `terraform.tfstate` on your computer. The state
contains the CouchDB password and the DuckDNS token. If you lose the file, OpenTofu can
no longer manage the server. You can keep the state in a private Cloud Storage bucket
instead. This does not change or restart the VM.

It stays free if the bucket uses the **Standard** class in **one** of `us-west1`,
`us-central1` or `us-east1` (not the multi-region `US`). The state file is a few KB.

```bash
PROJECT=<your-project-id>
BUCKET=$PROJECT-tfstate

# 1. Create a private, versioned bucket
gcloud storage buckets create gs://$BUCKET --project $PROJECT \
  --location us-central1 --default-storage-class STANDARD \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets update gs://$BUCKET --versioning

# 2. Only if you use the service account (Option B): give it access to this bucket
gcloud storage buckets add-iam-policy-binding gs://$BUCKET \
  --member "serviceAccount:tofu-livesync@$PROJECT.iam.gserviceaccount.com" \
  --role roles/storage.objectAdmin

# 3. Point OpenTofu at the bucket (git ignores backend.tf)
cp backend.tf.example backend.tf     # then set the bucket name in backend.tf

# 4. Copy the existing state into the bucket, then check
tofu init -migrate-state             # answer "yes"
tofu plan                            # expect: No changes
```

When `tofu plan` shows `No changes`, you can delete the local `terraform.tfstate` and
`terraform.tfstate.backup`.

## Connect Obsidian

**Before you start:** back up the vault, and turn off Remotely Save (or any other sync)
for this vault. Two sync tools writing to the same vault is how notes get lost.

On the **first device** (the one with the most up-to-date vault):

1. Install and enable **Self-hosted LiveSync** from Community plugins.
2. Open its setup wizard and choose CouchDB, entering manually:
   - URI: `tofu output -raw livesync_url`
   - Username / password: `tofu output -raw couchdb_user` / `tofu output -raw couchdb_password`
   - Database name: e.g. `obsidian` (the plugin creates it)
3. Run **Check server requirements / Test connection** — everything should pass,
   because the CouchDB settings are already applied.
4. **Turn on end-to-end encryption** and pick a passphrase you store in your password
   manager. Without it, anyone who reaches the database can read your notes.
5. Let it upload the vault to the server (first sync of ~250 MB takes a few minutes).
6. Use **Copy setup URI** to export the settings.

On **every other device**: install the plugin, choose **Use setup URI**, paste it, and
let it fetch from the server into an empty (or backed-up) vault.

Exact button names change between plugin versions; the plugin's
[quick setup guide](https://github.com/vrtmrz/obsidian-livesync) is the reference.

## Day-to-day operations

| Task | Command |
|---|---|
| SSH into the VM | `$(tofu output -raw ssh_command)` |
| CouchDB admin UI (Fauxton) | `$(tofu output -raw couchdb_admin_ui_tunnel)` then open <http://localhost:5984/_utils> |
| Logs | `sudo docker compose -f /opt/livesync/docker-compose.yml logs -f` |
| Update CouchDB / Caddy images | `cd /opt/livesync && sudo docker compose pull && sudo docker compose up -d` |
| Check DuckDNS updater | `systemctl list-timers duckdns-update.timer` and `journalctl -u duckdns-update` |
| Disk usage | `df -h /mnt/livesync-data` |

### Changing the server config

cloud-init only runs on the first boot, so edits to `templates/cloud-init.yaml.tftpl`
(or to the DuckDNS token) are ignored on the running VM. Either edit the files under
`/opt/livesync` on the VM directly, or re-create the VM:

```bash
tofu apply -replace=google_compute_instance.vm
```

Re-creating is safe: CouchDB data and certificates live on the separate data disk, which
is re-attached and **not** reformatted. The CouchDB password stays the same (it's in the
OpenTofu state).

### Destroying

The data disk has `prevent_destroy = true`, so `tofu destroy` stops with an error by design.
To really delete everything, remove that `lifecycle` block from `main.tf` first.

## Security notes

- Public surface is only Caddy on 80/443. CouchDB listens on `127.0.0.1`, the admin UI
  (`/_utils`) returns 404 publicly, SSH accepts only Google's IAP range with OS Login.
- CouchDB requires authentication for every request; the password is 40 random characters.
- **Secrets in state/metadata:** the CouchDB password and DuckDNS token are stored in the
  OpenTofu state and in the VM's metadata (readable by anyone with access to the project).
  Keep `terraform.tfstate` private and out of git (already in `.gitignore`), or move it
  to a private GCS bucket backend.
- Use LiveSync's end-to-end encryption so the server only ever stores encrypted chunks.

## Costs to watch

- Stay in us-west1 / us-central1 / us-east1, `e2-micro`, `pd-standard`. Changing any of
  these leaves the free tier.
- Don't reserve a static IP — that is charged.
- Disk snapshots are not free. Your synced devices already hold full copies of the vault;
  add snapshots later only if you want server-side backups.

## Troubleshooting

- **Certificate not issued:** check `nslookup <name>.duckdns.org` returns the VM IP and
  `sudo docker compose -f /opt/livesync/docker-compose.yml logs caddy`. Caddy retries on its own.
- **LiveSync says CORS / config problems:** open the admin UI through the tunnel and check
  the config, or compare with `/opt/livesync/couchdb/local.d/livesync.ini`.
- **IAP SSH fails:** your account needs `roles/iap.tunnelResourceAccessor` and
  `roles/compute.osAdminLogin` (project Owners already have these).
