#!/usr/bin/env bash
# Decides whether a failed archive run is worth a Slack message, and writes it.
#
#   notify.sh <message.json>
#
# In the environment: DOMAIN, PROBLEMS (the run's ALERT and FAIL lines, or empty), RUN_ID,
# RUN_URL, GITHUB_REPOSITORY, GITHUB_WORKFLOW_REF, GH_TOKEN, GITHUB_OUTPUT.
#
# An alert is told at once. A run that failed without one could not do its checks (Cert
# Spotter down, say), which passes by itself more often than not: it is told when it is
# the third failed run in a row. Writes `key` to GITHUB_OUTPUT when there is something to
# tell. The key names what is told and today's date (UTC), and the workflow tells each
# key once: the same again tomorrow, for as long as it lasts, and right away when there is
# another alert, or another certificate that could not be checked.
set -euo pipefail
: "${PROBLEMS?}"
out=$1
runs=3 # failed runs in a row, this one included

alerts=$(printf '%s\n' "$PROBLEMS" | grep '^ALERT: ' | sort -u || true)
failures=$(printf '%s\n' "$PROBLEMS" | grep '^FAIL: ' | sort -u || true)
# Of a failure, the certificates it names: the rest can differ from run to run.
about=$(printf '%s\n' "$alerts"; printf '%s\n' "$failures" | grep -oE '\b[0-9a-f]{64}\b' | sort -u || true)
key="$DOMAIN-$(date -u +%F)-$(printf '%s' "$about" | sha256sum | cut -c1-16)"

if [ -n "$alerts" ]; then
  key="alert-$key"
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
  key="broken-$key"
  title=":warning: *$DOMAIN: the certificate check has not finished for $runs runs or more.* A certificate that should not be there may go unnoticed."
fi
text=$(printf '%s\n' "$alerts" "$failures" | grep . || echo "The run's log says why.")

# The names in it come from certificates, which are anyone's: nothing in them may
# be read as Slack markup, a mention of a channel say.
jq -n --arg title "$title" --arg text "$text" --arg run "$RUN_URL" --arg repo "$GITHUB_REPOSITORY" '
  ($text | split("\n")) as $all
  | ($all[:10] | map(.[:400]) | join("\n") | gsub("&"; "&amp;") | gsub("<"; "&lt;") | gsub(">"; "&gt;") | gsub("`"; "\u0027")) as $text
  | (if ($all | length) > 10 then "\nand \(($all | length) - 10) more" else "" end) as $more
  | {text: "\($title)\n```\($text)\($more)```\n<\($run)|This run> · <https://github.com/\($repo)#when-a-run-is-red|What to do>"}' > "$out"
echo "key=$key" >> "$GITHUB_OUTPUT"
