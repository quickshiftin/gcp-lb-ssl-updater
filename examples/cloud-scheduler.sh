#!/bin/bash
#
# Create a Cloud Scheduler job to trigger SSL certificate renewal
#
# ============================================================================
# EXAMPLE CONFIGURATION - CUSTOMIZE BEFORE USE
# ============================================================================
# This is a template. Update the Configuration section below with your values.
# ============================================================================
#
# This script creates a scheduler that runs monthly on the 1st at midnight UTC.
# Let's Encrypt certificates are valid for 90 days, so monthly renewal provides
# a comfortable safety margin.
#
# Prerequisites:
#   - Cloud Run job "ssl-updater" already deployed
#   - Cloud Scheduler API enabled
#   - Service account with Cloud Run Invoker role
#

set -e

# Configuration - modify these values
PROJECT_ID="your-project-id"
REGION="us-central1"
JOB_NAME="ssl-updater"
SCHEDULER_NAME="ssl-updater-monthly"
SCHEDULER_SA="scheduler-sa@${PROJECT_ID}.iam.gserviceaccount.com"

# Schedule: 1st of every month at midnight UTC
# Cron format: minute hour day-of-month month day-of-week
SCHEDULE="0 0 1 * *"

echo "Creating Cloud Scheduler job: $SCHEDULER_NAME"
echo "  Schedule: $SCHEDULE (1st of every month at midnight UTC)"
echo "  Target: Cloud Run job '$JOB_NAME' in $REGION"
echo ""

# Create the scheduler job
gcloud scheduler jobs create http "$SCHEDULER_NAME" \
  --project="$PROJECT_ID" \
  --location="$REGION" \
  --schedule="$SCHEDULE" \
  --uri="https://${REGION}-run.googleapis.com/apis/run.googleapis.com/v1/namespaces/${PROJECT_ID}/jobs/${JOB_NAME}:run" \
  --http-method=POST \
  --oauth-service-account-email="$SCHEDULER_SA" \
  --description="Monthly SSL certificate renewal for GCP Load Balancer"

echo ""
echo "Cloud Scheduler job created successfully!"
echo ""
echo "To test the scheduler immediately:"
echo "  gcloud scheduler jobs run $SCHEDULER_NAME --project=$PROJECT_ID --location=$REGION"
echo ""
echo "To view scheduler logs:"
echo "  gcloud logging read 'resource.type=cloud_scheduler_job AND resource.labels.job_id=$SCHEDULER_NAME' --project=$PROJECT_ID --limit=10"
