#!/usr/bin/env bash

set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 GITHUB_OWNER/REPOSITORY"
  exit 1
fi

GITHUB_REPOSITORY="$1"

PROJECT_ID="$(gcloud config get-value project 2>/dev/null)"

if [ -z "$PROJECT_ID" ] || [ "$PROJECT_ID" = "(unset)" ]; then
  echo "gcloudのプロジェクトが設定されていません。"
  echo "先に実行してください:"
  echo "  gcloud config set project YOUR_PROJECT_ID"
  exit 1
fi

PROJECT_NUMBER="$(
  gcloud projects describe "$PROJECT_ID" \
    --format="value(projectNumber)"
)"

DEPLOY_SA="github-deployer@$PROJECT_ID.iam.gserviceaccount.com"

echo "Project:    $PROJECT_ID"
echo "Repository: $GITHUB_REPOSITORY"
echo "Deploy SA:  $DEPLOY_SA"

gcloud iam service-accounts add-iam-policy-binding "$DEPLOY_SA" \
  --role="roles/iam.workloadIdentityUser" \
  --member="principalSet://iam.googleapis.com/projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/github-pool/attribute.repository/$GITHUB_REPOSITORY"

echo "WIF権限を付与しました。"