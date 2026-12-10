#!/usr/bin/env bash
# =============================================================================
# Re-indexes the knowledge base (start a Bedrock ingestion job).
# Run from the infra/ folder after "terraform init".
#
# Retries with growing waits, because Bedrock often answers "Too many
# requests" (429) right after the KB role is created, or when the account's
# embedding-model quota is low.
# =============================================================================
set -uo pipefail

SYNC_COMMAND=$(terraform output -raw kb_sync_command)
WAITS=(0 30 60 120 240) # seconds before each try
ERR=$(mktemp)

for i in "${!WAITS[@]}"; do
  sleep "${WAITS[$i]}"
  echo "Try $((i + 1))/${#WAITS[@]}: starting KB ingestion job..."

  if JOB=$(eval "$SYNC_COMMAND --query ingestionJob.ingestionJobId --output text" 2> "$ERR"); then
    echo "Started KB ingestion job: $JOB"
    [ -n "${GITHUB_STEP_SUMMARY:-}" ] && echo "Started KB ingestion job: \`$JOB\`" >> "$GITHUB_STEP_SUMMARY"
    exit 0
  fi

  cat "$ERR"
  # Only "too many requests" is worth waiting for; other errors fail at once.
  grep -qiE "too many requests|throttl|429" "$ERR" || exit 1
done

echo "::error::Bedrock kept throttling. Check Service Quotas > Amazon Bedrock > 'On-demand InvokeModel requests per minute for Amazon Titan Text Embeddings V2', then run the workflow with action sync-kb."
exit 1
