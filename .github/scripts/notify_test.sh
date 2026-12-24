#!/usr/bin/env bash
# Tests notify.sh with a stub in place of gh.
# shellcheck disable=SC2016,SC2034 # check evaluates its conditions itself
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
mkdir "$tmp/bin"
# Answers with $tmp/runs through the --jq filter it is given; fails when there is none.
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$2" > "$STUB_DIR/asked"
jq -r "$4" "$STUB_DIR/runs"
STUB
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" GITHUB_OUTPUT="$tmp/output" DOMAIN=gw.example RUN_ID=100 \
  RUN_URL=https://github.com/o/r/actions/runs/100 GITHUB_REPOSITORY=o/r \
  GITHUB_WORKFLOW_REF=o/r/.github/workflows/mainnet.yml@refs/heads/main

# decide <problems> <conclusion of run 99> <of 98> ...: sets key and text, empty for no message.
decide() {
  local id=99
  export PROBLEMS=$1
  shift
  rm -f "$tmp/message" "$tmp/asked"
  : > "$tmp/output"
  if [ "${1-}" = unlisted ]; then rm -f "$tmp/runs"; else
    # Newest first, as GitHub lists them: a later run, which does not count, then these.
    { echo '{"id":101,"conclusion":"success"}'
      for c in "$@"; do echo "{\"id\":$id,\"conclusion\":\"$c\"}"; id=$((id - 1)); done; } | jq -s '{workflow_runs: .}' > "$tmp/runs"
  fi
  "$here/notify.sh" "$tmp/message" > /dev/null 2>&1 || { echo "FAIL: notify.sh exited $?"; exit 1; }
  key=$(sed -n 's/^key=//p' "$tmp/output")
  text=$(jq -r .text "$tmp/message" 2> /dev/null || true)
}
bad=0
check() { # check <what> <bash condition>
  if ! eval "$2"; then echo "FAIL: $1 (key=$key text=$text)"; bad=1; fi
}

a='ALERT: unexplained certificate for gw.example: aaaa'
b='ALERT: unexplained certificate for gw.example: bbbb'
decide "$a" success
one=$key
check 'an alert is told at once' '[[ $key == alert-gw.example-$(date -u +%F)-* && $text == *aaaa* && $text == *actions/runs/100* ]]'
check 'an alert needs no list of runs' '[ ! -e "$tmp/asked" ]'
decide "$a
$b" success
two=$key
check 'another alert is another message' '[[ $key == alert-* && $key != "$one" && $text == *aaaa* && $text == *bbbb* ]]'
decide "$b
$a
$a" success
check 'the same alerts in another order are not' '[ "$key" = "$two" ]'

decide '' failure success failure
check 'the second failure in a row is not told' '[ -z "$key" ]'
check 'the calling workflow is the one asked about' 'grep -q "/workflows/mainnet.yml/runs?" "$tmp/asked"'
decide ''
check 'nor is the first run ever' '[ -z "$key" ]'
decide '' failure failure success
check 'the third is' '[[ $key == broken-gw.example-* && $text == *"not finished"* ]]'
decide '' failure cancelled timed_out success
check 'a cancelled run between them does not count' '[[ $key == broken-* ]]'
decide '' cancelled cancelled success
check 'nor as a failure' '[ -z "$key" ]'

# What pcverify cannot finish may be a forgery made so, not an outage: named, and not
# hidden by an outage told about earlier the same day.
decide '' failure failure
one=$key
c=$(printf 'ab%.0s' $(seq 32))
f="FAIL: certificate whose bundles pcverify could not finish checking for gw.example: $c issued 2026-12-24"
decide "$f" failure success
check 'an unfinished certificate waits for the third run too' '[ -z "$key" ]'
decide "$f" failure failure
check 'then it is named' '[[ $key == broken-* && $key != "$one" && $text == *"$c"* ]]'
two=$key
decide 'FAIL: cert spotter: 503 (Retry-After "27")' failure failure
check 'a failure that names no certificate is one message' '[[ $key == "$one" && $text == *"cert spotter: 503"* ]]'
decide "$f
$a" success
check 'an alert beside it is told at once, with both' '[[ $key == alert-* && $key != "$two" && $text == *aaaa* && $text == *"$c"* ]]'

decide '' unlisted
check 'it is told when the runs cannot be listed' '[[ $key == broken-* ]]'

decide 'ALERT: x by CN=<!channel> & `CN` <https://evil.example|click>' success
check 'a name cannot be markup' '[[ $text == *"CN=&lt;!channel&gt; &amp; '"'CN'"' &lt;https"* && $text != *"<!channel"* && $text != *"<https://evil"* ]]'
decide "$(for i in $(seq 30); do printf 'ALERT: %02d %0900d\n' "$i" 0; done)" success
check 'many alerts are cut short' '[[ $text == *"ALERT: 10 "* && $text != *"ALERT: 11 "* && $text == *"and 20 more"* && ${#text} -lt 5000 ]]'
[ "$bad" = 0 ] && echo ok
exit "$bad"
