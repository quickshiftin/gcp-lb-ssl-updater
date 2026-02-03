#!/bin/bash
#
# Set up IAM roles for the SSL updater service account
#
# ============================================================================
# EXAMPLE CONFIGURATION - REVIEW BEFORE USE
# ============================================================================
# This script grants IAM roles that may be broader than necessary for your
# environment. Review the roles and adjust based on your security requirements.
# Consider using more restrictive custom roles in production.
# ============================================================================
#
# This script creates a dedicated service account and grants it the minimum
# required permissions to:
#   - Validate domain ownership via Cloud DNS
#   - Upload SSL certificates to the load balancer
#   - Store certificates in Cloud Storage
#
# Usage:
#   ./setup-iam.sh your-project-id
#

set -e

if [ -z "$1" ]; then
    echo "Usage: $0 <project-id>"
    exit 1
fi

PROJECT_ID="$1"
SA_NAME="ssl-updater"
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

echo "Setting up IAM for SSL updater in project: $PROJECT_ID"
echo ""

# Create the service account
echo "Creating service account: $SA_NAME"
gcloud iam service-accounts create "$SA_NAME" \
    --project="$PROJECT_ID" \
    --display-name="SSL Certificate Updater" \
    --description="Service account for automated SSL certificate renewal"

echo ""
echo "Granting IAM roles..."

# DNS Admin - required for Let's Encrypt DNS-01 validation
echo "  - roles/dns.admin (DNS validation)"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="roles/dns.admin" \
    --quiet

# Compute Load Balancer Admin - required to upload certs and update proxy
echo "  - roles/compute.loadBalancerAdmin (certificate management)"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="roles/compute.loadBalancerAdmin" \
    --quiet

# Storage Object Admin - required for certificate persistence (optional)
echo "  - roles/storage.objectAdmin (certificate persistence)"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="roles/storage.objectAdmin" \
    --quiet

echo ""
echo "Service account created successfully!"
echo ""
echo "Service account email: $SA_EMAIL"
echo ""
echo "Next steps:"
echo "  1. Create a key for local development (optional):"
echo "     gcloud iam service-accounts keys create sa-key.json --iam-account=$SA_EMAIL"
echo ""
echo "  2. For Cloud Run, the service account can be attached directly:"
echo "     gcloud run jobs update ssl-updater --service-account=$SA_EMAIL"
echo ""
echo "  3. For DNS validation, you may also need a key stored in Secret Manager:"
echo "     gcloud secrets create ssl-updater-sa-key --data-file=sa-key.json"

# Create scheduler service account for invoking Cloud Run
SCHEDULER_SA_NAME="ssl-updater-scheduler"
SCHEDULER_SA_EMAIL="${SCHEDULER_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

echo ""
echo "Creating scheduler service account: $SCHEDULER_SA_NAME"
gcloud iam service-accounts create "$SCHEDULER_SA_NAME" \
    --project="$PROJECT_ID" \
    --display-name="SSL Updater Scheduler" \
    --description="Service account for Cloud Scheduler to invoke SSL updater"

# Cloud Run Invoker - required for scheduler to trigger the job
echo "  - roles/run.invoker (invoke Cloud Run jobs)"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SCHEDULER_SA_EMAIL}" \
    --role="roles/run.invoker" \
    --quiet

echo ""
echo "Scheduler service account: $SCHEDULER_SA_EMAIL"
echo ""
echo "IAM setup complete!"
