#!/bin/bash
#
# Library functions for SSL certificate management
#

canonCertName=
wildCertName=
date=$(date +%m-%d-%Y)
CERT_PATH="${CERT_BASE_PATH:-/var/ssl-certs}/$BUCKET_NAME"

function create_letsencrypt_paths
{
    echo "CERT_PATH: $CERT_PATH"
    if [ ! -d "$CERT_PATH" ]; then
        echo
        log_info "Creating directories for certbot output"
        mkdir -p "$CERT_PATH"/work
        mkdir -p "$CERT_PATH"/config
        mkdir -p "$CERT_PATH"/logs
    fi
}

function download_certs_from_storage
{
    echo
    log_info "Syncing certbot files from Cloud Storage"
    gsutil -m rsync -r gs://"$BUCKET_NAME"/config "$CERT_PATH"/config
    gsutil -m rsync -r gs://"$BUCKET_NAME"/work "$CERT_PATH"/work
    gsutil -m rsync -r gs://"$BUCKET_NAME"/logs "$CERT_PATH"/logs
}

function upload_certs_to_storage
{
    echo
    log_info "Syncing certbot files to Cloud Storage"
    gsutil -m rsync -rd "$CERT_PATH"/config gs://"$BUCKET_NAME"/config
    gsutil -m rsync -rd "$CERT_PATH"/work gs://"$BUCKET_NAME"/work
    gsutil -m rsync -rd "$CERT_PATH"/logs gs://"$BUCKET_NAME"/logs
}

#----------------------------------------------
# Select which cert we're going to use
# and fetch it from letsencrypt
#
# Args:
#   -c  Canonical certificate (example.com)
#   -w  Wildcard certificate (*.example.com)
#----------------------------------------------
function renew_cert
{
    local cert_flag="$1"
    local certname="*.${DOMAIN_NAME}"

    if [[ "$cert_flag" == *"-c"* ]]; then
        certname="${DOMAIN_NAME}"
    fi

    echo
    log_info "Running Letsencrypt for $certname"

    local certbot_cmd="certbot certonly \
        --dns-google \
        --dns-google-credentials \"$SERVICE_ACCOUNT_PATH\" \
        --non-interactive --agree-tos \
        -m \"$LETSENCRYPT_EMAIL\" \
        --force-renewal \
        --work-dir \"$CERT_PATH/work\" \
        --config-dir \"$CERT_PATH/config\" \
        --logs-dir \"$CERT_PATH/logs\" \
        -d \"$certname\""

    echo "Command: $certbot_cmd"

    if [ "${DRY:-0}" -eq 0 ]; then
        certbot certonly \
            --dns-google \
            --dns-google-credentials "$SERVICE_ACCOUNT_PATH" \
            --non-interactive --agree-tos \
            -m "$LETSENCRYPT_EMAIL" \
            --force-renewal \
            --work-dir "$CERT_PATH/work" \
            --config-dir "$CERT_PATH/config" \
            --logs-dir "$CERT_PATH/logs" \
            -d "$certname"

        if [ "$?" -gt 0 ]; then
            echo "certbot failed with error code: $?"
            exit 99
        fi
    else
        certbot certonly \
            --dns-google \
            --dns-google-credentials "$SERVICE_ACCOUNT_PATH" \
            --non-interactive --agree-tos \
            -m "$LETSENCRYPT_EMAIL" \
            --force-renewal \
            --work-dir "$CERT_PATH/work" \
            --config-dir "$CERT_PATH/config" \
            --logs-dir "$CERT_PATH/logs" \
            -d "$certname" \
            --dry-run

        if [ "$?" -gt 0 ]; then
            echo "certbot (dry-run) failed with error code: $?"
            exit 99
        fi
    fi
}

#----------------------------------------------
# Upload cert to the load balancer
#
# Args:
#   -c  Canonical certificate
#   -w  Wildcard certificate
#----------------------------------------------
function upload_cert_to_lb
{
    local FULL_CERT_PATH
    if [[ "$@" == *"-c"* ]]; then
        FULL_CERT_PATH="$CERT_PATH/config/live/${DOMAIN_NAME}"
    else
        FULL_CERT_PATH="$CERT_PATH/config/live/${DOMAIN_NAME}-0001"
    fi

    local certpath="${FULL_CERT_PATH}/fullchain.pem"
    local keypath="${FULL_CERT_PATH}/privkey.pem"

    # Create a name for the cert based on date and environment
    local certName="letsencrypt-ssl-cert-${GT_ENV}-${date}"
    if [[ "$@" == *"-c"* ]]; then
        certName="letsencrypt-ssl-cert-canon-${GT_ENV}-${date}"
        canonCertName="$certName"
    else
        wildCertName="$certName"
    fi

    echo
    log_info "Looking for existing certificate resource: $certName"
    echo "gcloud compute ssl-certificates list --filter=name=$certName"

    local resourceExists
    resourceExists=$(gcloud compute ssl-certificates list --filter="name=$certName" 2>&1 | grep -c "$certName")

    if [ "$resourceExists" -eq 1 ]; then
        echo
        log_info "Certificate resource already exists on load balancer"
    else
        echo
        log_info "Creating certificate resource on load balancer"
        echo "gcloud compute ssl-certificates create $certName --certificate $certpath --private-key $keypath"

        if [ "${DRY:-0}" -eq 0 ]; then
            gcloud compute ssl-certificates create "$certName" \
                --certificate "$certpath" \
                --private-key "$keypath"
        fi

        # Verify creation
        resourceExists=$(gcloud compute ssl-certificates list --filter="name=$certName" 2>&1 | grep -c "$certName")
        if [ "$resourceExists" -eq 0 ]; then
            echo "Failed to create new certificate resource on load balancer"
            exit 1
        fi
    fi
}

#----------------------------------------------
# Delete unused SSL certificates from GCP
# Keeps certificates currently attached to proxies
#----------------------------------------------
function scrub_old_certs
{
    # Get list of certs being used, and build a filter string excluding them
    local filter
    filter='name != '$(gcloud compute target-https-proxies list | awk '{ print $2 }' | tail -n 1 | sed 's/,/ AND  name != /')

    # Delete any unused certificates
    gcloud compute ssl-certificates list --filter="$filter" | awk '{ print $1 }' | tail -n +2 \
        | xargs gcloud compute ssl-certificates delete --quiet
}

#----------------------------------------------
# Logging helper
#----------------------------------------------
function log_info
{
    echo "[INFO] $1"
}
