#!/bin/bash
#
# Main script for updating SSL certificates on GCP Load Balancer
#
# Required environment variables:
#   DOMAIN_NAME          - Your domain (e.g., example.com)
#   SSL_PROXY            - GCP target HTTPS proxy name
#   BUCKET_NAME          - Cloud Storage bucket for cert persistence
#   SERVICE_ACCOUNT_PATH - Path to GCP service account JSON
#   LETSENCRYPT_EMAIL    - Email for Let's Encrypt
#   GT_ENV               - Environment identifier (e.g., prod, staging)
#
# Optional environment variables:
#   DRY                   - Set to 1 for dry run (default: 0)
#   DOWNLOAD_FROM_STORAGE - Set to 1 to download existing certs (default: 0)
#   UPLOAD_TO_STORAGE     - Set to 1 to upload certs to storage (default: 0)
#   CERT_BASE_PATH        - Base path for cert storage (default: /var/ssl-certs)
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load the library
. "$SCRIPT_DIR/update-lib.sh"

# Validate required environment variables
required_vars=("DOMAIN_NAME" "SSL_PROXY" "BUCKET_NAME" "SERVICE_ACCOUNT_PATH" "LETSENCRYPT_EMAIL" "GT_ENV")
for var in "${required_vars[@]}"; do
    if [ -z "${!var}" ]; then
        echo "ERROR: Required environment variable $var is not set"
        exit 1
    fi
done

echo '=============================================='
echo ' GCP Load Balancer SSL Certificate Updater'
echo '=============================================='
echo
echo "Domain:      $DOMAIN_NAME"
echo "SSL Proxy:   $SSL_PROXY"
echo "Environment: $GT_ENV"
echo "Dry Run:     ${DRY:-0}"
echo

if [ "${DRY:-0}" -eq 1 ]; then
    log_info "------ UPDATING SSL CERTIFICATES (DRY RUN) ------"
else
    log_info "------ UPDATING SSL CERTIFICATES (LIVE RUN) ------"
fi

create_letsencrypt_paths

echo
log_info "Current target-https-proxy status"
echo "gcloud compute target-https-proxies list --filter=name=$SSL_PROXY"
gcloud compute target-https-proxies list --filter="name=$SSL_PROXY"

echo
log_info "Looking up existing HTTPS proxies for: $SSL_PROXY"
targetCount=$(gcloud compute target-https-proxies list | grep -c "$SSL_PROXY" || true)
echo "Found $targetCount existing proxies"

if [ "${DOWNLOAD_FROM_STORAGE:-0}" -eq 1 ]; then
    log_info "Downloading existing certificates from Cloud Storage"
    download_certs_from_storage
fi

#--------------------------------------------------------------------------------------------
# Get certificates from Let's Encrypt
# Fetch both canonical (example.com) and wildcard (*.example.com) certificates
#--------------------------------------------------------------------------------------------
echo
log_info "Fetching new certificates from Let's Encrypt"
renew_cert -c
renew_cert -w

if [ "${UPLOAD_TO_STORAGE:-0}" -eq 1 ]; then
    echo
    log_info "Syncing certbot files to Cloud Storage"
    upload_certs_to_storage
fi

if [ "${DRY:-0}" -ne 1 ]; then
    echo
    log_info "Uploading new certificates to the load balancer"
    upload_cert_to_lb -w
    upload_cert_to_lb -c

    #--------------------------------------------------------------------------------------------
    # Activate the new certificates
    #--------------------------------------------------------------------------------------------

    echo
    log_info "Updating load balancer configuration"

    # Verify proxy exists
    targetCount=$(gcloud compute target-https-proxies list | grep -c "$SSL_PROXY" || true)

    if [ "$targetCount" -eq 1 ]; then
        echo "Updating existing HTTPS proxy with new certificates..."
        echo "gcloud compute target-https-proxies update $SSL_PROXY --ssl-certificates $canonCertName,$wildCertName"

        gcloud compute target-https-proxies update "$SSL_PROXY" --ssl-certificates "$canonCertName,$wildCertName"

        if [ $? -eq 0 ]; then
            echo "Success: $SSL_PROXY updated with new certificates"
        else
            echo "Error: Failed to update $SSL_PROXY"
            exit $?
        fi
    else
        echo "Warning: Expected 1 HTTPS proxy named '$SSL_PROXY', found $targetCount"
        echo "Please verify your SSL_PROXY configuration"
        exit 1
    fi
fi

echo
log_info "SSL certificate update complete!"
