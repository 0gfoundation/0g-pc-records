#!/usr/bin/env bash
# Decides whether a failed archive run is worth a Slack message, and writes it.
#
#   notify.sh <message.json>
#
# In the environment: DOMAIN, ALERTS (the run's ALERT lines, one per line, or empty),
# RUN_ID, RUN_URL, GITHUB_REPOSITORY, GITHUB_WORKFLOW_REF, GH_TOKEN, GITHUB_OUTPUT.
#
# An alert is told at once. A run that failed without one could not do its checks (Cert
# Spotter down, say), which passes by itself more often than not: it is told when it is
# the third failed run in a row. Writes `key` to GITHUB_OUTPUT when there is something to
# tell. The key names what is told and today's date (UTC), and the workflow tells each
# key once: the same alert again tomorrow, for as long as it lasts, and another alert
# right away.
set -euo pipefail
: "${ALERTS?}"
out=$1
runs=3 # failed runs in a row, this one included

alerts=$(printf '%s\n' "$ALERTS" | grep '^ALERT: ' | sort -u || true)
today=$(date -u +%F)

if [ -n "$alerts" ]; then
  key="alert-$DOMAIN-$today-$(printf '%s' "$alerts" | sha256sum | cut -c1-16)"
  title=":rotating_light: *$DOMAIN: the certificate check raised an alert*"
else
  # The workflow that called _archive.yml, by its file name.
  workflow=${GITHUB_WORKFLOW_REF%@*}
  workflow=${workflow##*/}
  # The runs before this one, newest first. A cancelled one says nothing either way.
  # When they cannot be listed, tell: better once too often.
  if before=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow/runs?branch=main&status=completed&per_page=20" \
    --jq ".workflow_runs[] | select(.id < $RUN_ID and .conclusion != \"cancelled\") | .conclusion"); then
    failed=$(printf '%s\n' "$before" | head -n $((runs - 1)) | grep -cvE '^(success)?$' || true)
    if [ "$failed" -lt $((runs - 1)) ]; then
      echo "the check did not finish, but fewer than $runs runs in a row failed: not told"
      exit 0
    fi
  fi
  key="broken-$DOMAIN-$today"
  title=":warning: *$DOMAIN: the certificate check has not finished for $runs runs or more*"
  alerts="Until it does, a certificate nothing explains would go unnoticed."
fi

# The names in an alert come from certificates, which are anyone's: nothing in them may
# be read as Slack markup, a mention of a channel say.
jq -n --arg title "$title" --arg alerts "$alerts" --arg run "$RUN_URL" --arg repo "$GITHUB_REPOSITORY" '
  ($alerts | split("\n")) as $all
  | ($all[:10] | map(.[:400]) | join("\n") | gsub("&"; "&amp;") | gsub("<"; "&lt;") | gsub(">"; "&gt;") | gsub("`"; "\u0027")) as $text
  | (if ($all | length) > 10 then "\nand \(($all | length) - 10) more" else "" end) as $more
  | {text: "\($title)\n```\($text)\($more)```\n<\($run)|This run> · <https://github.com/\($repo)#when-a-run-is-red|What to do>"}' > "$out"
echo "key=$key" >> "$GITHUB_OUTPUT"
