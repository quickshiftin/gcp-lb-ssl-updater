# GCP Load Balancer SSL Updater

Automated Let's Encrypt SSL certificate renewal for Google Cloud Load Balancers.

This tool uses [certbot](https://certbot.eff.org/) with DNS-01 validation via Google Cloud DNS to obtain SSL certificates and automatically upload them to your GCP Load Balancer.

## Features

- Automatic certificate renewal using Let's Encrypt
- DNS-01 challenge validation via Google Cloud DNS
- Supports both canonical (`example.com`) and wildcard (`*.example.com`) certificates
- Certificate persistence to Cloud Storage
- Automatic load balancer configuration updates
- Dry-run mode for testing
- Docker support for containerized deployments

## Prerequisites

- Google Cloud Platform account with:
  - Cloud DNS zone for your domain
  - HTTPS Load Balancer with target-https-proxy configured
  - Cloud Storage bucket (optional, for certificate persistence)
- Service account with the following roles:
  - `roles/dns.admin` (for DNS-01 validation)
  - `roles/compute.loadBalancerAdmin` (for updating load balancer)
  - `roles/storage.objectAdmin` (if using Cloud Storage persistence)

## Quick Start

### 1. Clone the repository

```bash
git clone https://github.com/your-org/gcp-lb-ssl-updater.git
cd gcp-lb-ssl-updater
```

### 2. Configure environment variables

```bash
cp .env.example .env
# Edit .env with your configuration
```

### 3. Run the updater

```bash
# Source your environment variables
source .env

# Run with dry-run first to verify configuration
DRY=1 ./update-ssl.sh

# Run for real
./update-ssl.sh
```

## Configuration

| Variable | Required | Description |
|----------|----------|-------------|
| `DOMAIN_NAME` | Yes | Your domain (e.g., `example.com`) |
| `SSL_PROXY` | Yes | GCP target HTTPS proxy name |
| `BUCKET_NAME` | Yes | Cloud Storage bucket for certificate persistence |
| `SERVICE_ACCOUNT_PATH` | Yes | Path to GCP service account JSON file |
| `LETSENCRYPT_EMAIL` | Yes | Email for Let's Encrypt registration |
| `GT_ENV` | Yes | Environment identifier (e.g., `prod`, `staging`) |
| `DRY` | No | Set to `1` for dry run (default: `0`) |
| `DOWNLOAD_FROM_STORAGE` | No | Set to `1` to download existing certs before renewal |
| `UPLOAD_TO_STORAGE` | No | Set to `1` to upload certs to Cloud Storage after renewal |
| `CERT_BASE_PATH` | No | Base path for local cert storage (default: `/var/ssl-certs`) |

## Docker Usage

### Build the image

```bash
docker build -t gcp-lb-ssl-updater .
```

### Run with Docker

```bash
docker run --rm \
  -e DOMAIN_NAME=example.com \
  -e SSL_PROXY=my-https-proxy \
  -e BUCKET_NAME=my-cert-bucket \
  -e LETSENCRYPT_EMAIL=admin@example.com \
  -e GT_ENV=prod \
  -v /path/to/service-account.json:/secrets/sa.json:ro \
  -e SERVICE_ACCOUNT_PATH=/secrets/sa.json \
  gcp-lb-ssl-updater
```

## GCP Cloud Run Deployment

This tool is designed to run as a scheduled Cloud Run job, triggered monthly by Cloud Scheduler.

### Architecture

```
Cloud Scheduler (monthly) → Cloud Run Job → Let's Encrypt → GCP Load Balancer
                                    ↓
                            Cloud Storage (cert persistence)
```

### 1. Set up IAM

Use the provided script to create service accounts with the required permissions:

```bash
./examples/setup-iam.sh YOUR_PROJECT_ID
```

This creates:
- `ssl-updater@PROJECT.iam.gserviceaccount.com` - for certificate operations
- `ssl-updater-scheduler@PROJECT.iam.gserviceaccount.com` - for Cloud Scheduler

### 2. Store credentials in Secret Manager

The DNS validation requires a service account key:

```bash
# Create a key for the ssl-updater service account
gcloud iam service-accounts keys create sa-key.json \
  --iam-account=ssl-updater@YOUR_PROJECT.iam.gserviceaccount.com

# Store it in Secret Manager
gcloud secrets create ssl-updater-sa-key --data-file=sa-key.json

# Clean up the local key
rm sa-key.json
```

### 3. Build and push the container

```bash
# One-time build
gcloud builds submit --tag gcr.io/YOUR_PROJECT/gcp-lb-ssl-updater

# Or use Cloud Build for CI/CD (see cloudbuild.yaml)
```

### 4. Deploy the Cloud Run job

Edit `examples/cloud-run-job.yaml` with your configuration, then deploy:

```bash
gcloud run jobs replace examples/cloud-run-job.yaml --region=us-central1
```

Or create manually:

```bash
gcloud run jobs create ssl-updater \
  --image gcr.io/YOUR_PROJECT/gcp-lb-ssl-updater \
  --region us-central1 \
  --service-account ssl-updater@YOUR_PROJECT.iam.gserviceaccount.com \
  --set-env-vars "DOMAIN_NAME=example.com,SSL_PROXY=my-proxy,BUCKET_NAME=my-bucket,LETSENCRYPT_EMAIL=admin@example.com,GT_ENV=prod,DOWNLOAD_FROM_STORAGE=1,UPLOAD_TO_STORAGE=1" \
  --set-secrets "SERVICE_ACCOUNT_PATH=ssl-updater-sa-key:latest" \
  --task-timeout=15m \
  --max-retries=1
```

### 5. Set up Cloud Scheduler

Edit and run `examples/cloud-scheduler.sh`:

```bash
./examples/cloud-scheduler.sh
```

This creates a monthly schedule (1st of each month at midnight UTC). Let's Encrypt certificates are valid for 90 days, so monthly renewal provides a comfortable safety margin.

### 6. Test the setup

Trigger the job manually to verify everything works:

```bash
gcloud run jobs execute ssl-updater --region=us-central1
```

Monitor the execution:

```bash
gcloud run jobs executions list --job=ssl-updater --region=us-central1
```

### CI/CD with Cloud Build

The included `cloudbuild.yaml` automates building and deploying updates. Set up a Cloud Build trigger on your repository for automatic deployments on push.

## Certificate Management

### Certificate Naming

Certificates are named using the pattern: `letsencrypt-ssl-cert-{canon|wild}-{ENV}-{DATE}`

For example:
- `letsencrypt-ssl-cert-canon-prod-01-15-2024` (canonical)
- `letsencrypt-ssl-cert-prod-01-15-2024` (wildcard)

### Certificate Cleanup

GCP Load Balancers have a limit of 30 SSL certificates. The `scrub_old_certs` function in `update-lib.sh` can be used to remove unused certificates:

```bash
source update-lib.sh
scrub_old_certs
```

### Certificate Persistence

When `UPLOAD_TO_STORAGE=1`, certificates are synced to Cloud Storage for persistence across runs. This is useful for:
- Avoiding Let's Encrypt rate limits
- Disaster recovery
- Multi-region deployments

## Troubleshooting

### DNS validation fails

- Ensure the service account has `roles/dns.admin` on your Cloud DNS zone
- Verify the domain is using Google Cloud DNS nameservers
- Check DNS propagation (may take a few minutes)

### Load balancer update fails

- Verify the service account has `roles/compute.loadBalancerAdmin`
- Check that `SSL_PROXY` matches your target-https-proxy name exactly
- Run `gcloud compute target-https-proxies list` to verify

### Certificate already exists

The tool will reuse existing certificates with the same name. If you need to force renewal, either:
- Wait for the next day (date is part of the certificate name)
- Manually delete the existing certificate from GCP

## Local Development

### Dependencies

- `certbot` with `certbot-dns-google` plugin
- `gcloud` CLI (authenticated)
- `gsutil` (for Cloud Storage operations)

### Install on Debian/Ubuntu

```bash
apt-get install python3-certbot python3-certbot-dns-google google-cloud-cli
```

### Install on macOS

```bash
brew install certbot
pip install certbot-dns-google
brew install google-cloud-sdk
```

## Example Files

The `examples/` directory contains starter configuration files. **These are templates that require customization for your environment** - review and modify values like project IDs, regions, domain names, and service account emails before use.

| File | Description |
|------|-------------|
| [`cloud-run-job.yaml`](examples/cloud-run-job.yaml) | Cloud Run job definition - update environment variables and secrets |
| [`cloud-scheduler.sh`](examples/cloud-scheduler.sh) | Cloud Scheduler setup - update project ID, region, and service account |
| [`setup-iam.sh`](examples/setup-iam.sh) | IAM setup script - review roles for your security requirements |

## Sponsor

This project was originally developed by and open-sourced with support from [Golden Ticket](https://goldenticket.xyz).

## License

MIT License - see [LICENSE](LICENSE) for details.

## Contributing

Contributions are welcome! Please open an issue or submit a pull request.
