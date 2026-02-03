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

This tool works well as a scheduled Cloud Run job:

### 1. Build and push to Container Registry

```bash
gcloud builds submit --tag gcr.io/YOUR_PROJECT/gcp-lb-ssl-updater
```

### 2. Create a Cloud Run job

```bash
gcloud run jobs create ssl-updater \
  --image gcr.io/YOUR_PROJECT/gcp-lb-ssl-updater \
  --set-env-vars DOMAIN_NAME=example.com,SSL_PROXY=my-proxy,... \
  --service-account your-service-account@YOUR_PROJECT.iam.gserviceaccount.com \
  --region us-central1
```

### 3. Schedule with Cloud Scheduler

```bash
gcloud scheduler jobs create http ssl-updater-schedule \
  --schedule "0 0 1 * *" \
  --uri "https://us-central1-run.googleapis.com/apis/run.googleapis.com/v1/namespaces/YOUR_PROJECT/jobs/ssl-updater:run" \
  --http-method POST \
  --oauth-service-account-email your-scheduler-sa@YOUR_PROJECT.iam.gserviceaccount.com
```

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

## License

MIT License - see [LICENSE](LICENSE) for details.

## Contributing

Contributions are welcome! Please open an issue or submit a pull request.
