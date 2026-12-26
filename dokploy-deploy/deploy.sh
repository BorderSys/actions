#!/usr/bin/env bash
# Deploys one compose stack and waits for it. The stack's own status can be left
# over from an earlier deploy, so this follows the new deployment record.
set -euo pipefail

api() {
  curl --fail-with-body -sS -m 30 \
    -H @<(printf 'x-api-key: %s' "$API_KEY") \
    "$@"
}

# Prints the stack's newest deployment as "id status".
newest() {
  api "$DOKPLOY_URL/api/deployment.allByCompose?composeId=$COMPOSE_ID" |
    jq -r 'max_by(.createdAt) | "\(.deploymentId // "none") \(.status // "none")"'
}

# An unset GitHub variable or secret arrives here as an empty string.
: "${DOKPLOY_URL:?is empty. Set dokploy-url}"
: "${API_KEY:?is empty. Set api-key}"
: "${COMPOSE_ID:?is empty. Set compose-id}"

row=$(newest)
previous=${row%% *}

jq -n --arg id "$COMPOSE_ID" --arg title "$TITLE" '{composeId: $id, title: $title}' |
  api -o /dev/null -H "Content-Type: application/json" --data-binary @- \
    "$DOKPLOY_URL/api/compose.deploy"

echo "$NAME: requested"

deadline=$((SECONDS + TIMEOUT_MINUTES * 60))

while ((SECONDS < deadline)); do
  sleep "$POLL_SECONDS"

  # One missed poll is not a failed deploy.
  row=$(newest) || continue
  [[ "${row%% *}" != "$previous" ]] || continue

  case "${row#* }" in
    done)
      echo "$NAME: deployed"
      exit 0
      ;;
    error | cancelled)
      echo "$NAME: ${row#* }. The log is in Dokploy." >&2
      exit 1
      ;;
  esac
done

echo "$NAME: timed out after $TIMEOUT_MINUTES minutes" >&2
exit 1
