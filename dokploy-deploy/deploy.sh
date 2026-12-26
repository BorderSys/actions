#!/usr/bin/env bash
# Deploys one compose stack or one application and waits for it. Its own status can
# be left over from an earlier deploy, so this follows the new deployment record.
set -euo pipefail

api() {
  curl --fail-with-body -sS -m 30 \
    -H @<(printf 'x-api-key: %s' "$API_KEY") \
    "$@"
}

# Prints the newest deployment as "id status".
newest() {
  api "$DOKPLOY_URL/api/$list?$id_name=$id" |
    jq -r 'max_by(.createdAt) | "\(.deploymentId // "none") \(.status // "none")"'
}

# An unset GitHub variable or secret arrives here as an empty string.
: "${DOKPLOY_URL:?is empty. Set dokploy-url}"
: "${API_KEY:?is empty. Set api-key}"

if [[ -n "$COMPOSE_ID" && -n "$APPLICATION_ID" ]]; then
  echo "Set compose-id or application-id, not both" >&2
  exit 1
elif [[ -n "$COMPOSE_ID" ]]; then
  id=$COMPOSE_ID
  id_name=composeId
  deploy=compose.deploy
  list=deployment.allByCompose
elif [[ -n "$APPLICATION_ID" ]]; then
  id=$APPLICATION_ID
  id_name=applicationId
  deploy=application.deploy
  list=deployment.all
else
  echo "compose-id and application-id are both empty. Set one" >&2
  exit 1
fi

row=$(newest)
previous=${row%% *}

jq -n --arg name "$id_name" --arg id "$id" --arg title "$TITLE" '{($name): $id, title: $title}' |
  api -o /dev/null -H "Content-Type: application/json" --data-binary @- \
    "$DOKPLOY_URL/api/$deploy"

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
