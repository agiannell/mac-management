#!/bin/bash
# Spike 0.1: do our mandatory Chrome URL lists merge with the district's cloud
# policy in the school profile, or replace it?
#
#   sudo ./spike.sh apply  <kid> <test-site> <youtube-video-id>
#   sudo ./spike.sh status <kid>
#   sudo ./spike.sh undo   <kid>
#
# Run undo as soon as testing is done. Run it at once if the district-blocked
# site (D) becomes reachable or chrome://policy opens in the school profile:
# that means our lists replaced the district's.

set -euo pipefail

managed_root="/Library/Managed Preferences"
machine_plist="$managed_root/com.google.Chrome.plist"
marker_key="FamilyMacSpike"
marker_value="chrome-merge"
scratch=""

trap 'rm -f "$scratch"' EXIT

fail() {
  echo "error: $*" >&2
  exit 1
}

require_root() {
  [[ $EUID -eq 0 ]] || fail "run with sudo"
}

require_valid_username() {
  [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || fail "not a valid username: $1"
}

require_kid() {
  local kid="$1"
  id -u "$kid" >/dev/null 2>&1 || fail "no such user: $kid"
  [[ -d "$managed_root/$kid" ]] || fail "no managed preferences folder for $kid"
}

require_valid_site() {
  [[ "$1" =~ ^[A-Za-z0-9.-]+(/[A-Za-z0-9._/-]*)?$ ]] || fail "test site must be a host with an optional path, like example.org/page: $1"
}

require_valid_video_id() {
  [[ "$1" =~ ^[A-Za-z0-9_-]{11}$ ]] || fail "YouTube video ID must be 11 characters of letters, digits, _ or -: $1"
}

kid_plist() {
  echo "$managed_root/$1/com.google.Chrome.plist"
}

is_ours() {
  [[ "$(plutil -extract "$marker_key" raw -o - "$1" 2>/dev/null)" == "$marker_value" ]]
}

install_plist() {
  local json="$1" destination="$2"
  scratch="$(mktemp)" || return 1
  echo "$json" | plutil -convert xml1 -o "$scratch" - || return 1
  plutil -lint "$scratch" >/dev/null || return 1
  install -m 644 -o root -g wheel "$scratch" "$destination" || return 1
  rm -f "$scratch"
  echo "wrote $destination"
}

print_checklist() {
  cat <<'EOF'

Applied. Quit Chrome fully in the kid's session (Cmd-Q) and reopen it.

1. Personal profile, chrome://policy: our URLBlocklist and URLAllowlist show as
   Source "Platform", Level "Mandatory", and PolicyListMultipleSourceMergeList is set.
   If they're missing, run `sudo killall cfprefsd` and reopen Chrome, or log the
   kid out and back in.
2. School profile:
   - D (district-blocked site): still blocked?   If not, run undo NOW.
   - chrome://policy: still blocked?              If not, run undo NOW.
   - T (our test site): blocked?
   - youtube.com blocked; youtube.com/embed/<id> plays; the approved
     watch?v=<id> plays; any other watch?v= is blocked?
   - Anything that didn't load before applying now loads? That's a loosening.
3. Run undo.

Outcome: merged (D and T blocked), replaced (D allowed, T blocked), or
lost (D blocked, T allowed).
EOF
}

apply() {
  local kid="$1" test_site="$2" video_id="$3"
  require_kid "$kid"
  require_valid_site "$test_site"
  require_valid_video_id "$video_id"

  local kid_file
  kid_file="$(kid_plist "$kid")"
  [[ ! -e "$machine_plist" ]] || fail "$machine_plist already exists; not ours, refusing to overwrite"
  [[ ! -e "$kid_file" ]] || fail "$kid_file already exists; not ours, refusing to overwrite"

  install_plist "{
    \"$marker_key\": \"$marker_value\",
    \"PolicyListMultipleSourceMergeList\": [\"URLBlocklist\", \"URLAllowlist\"]
  }" "$machine_plist" || fail "could not write $machine_plist"

  if ! install_plist "{
    \"$marker_key\": \"$marker_value\",
    \"URLBlocklist\": [\"$test_site\", \"youtube.com\"],
    \"URLAllowlist\": [\"youtube.com/embed\", \"youtube-nocookie.com\", \"youtube.com/watch?v=$video_id\"]
  }" "$kid_file"; then
    rm -f "$machine_plist"
    fail "could not write $kid_file; removed $machine_plist again"
  fi

  print_checklist
}

status() {
  local kid="$1"

  local file
  for file in "$machine_plist" "$(kid_plist "$kid")"; do
    echo "== $file"
    if [[ -e "$file" ]]; then
      ls -l "$file"
      plutil -p "$file"
    else
      echo "(absent)"
    fi
  done
}

remove_if_ours() {
  local file="$1"
  if [[ ! -e "$file" ]]; then
    echo "absent: $file"
  elif is_ours "$file"; then
    rm -f "$file"
    echo "removed: $file"
  else
    echo "left alone (no $marker_key marker, not ours): $file"
  fi
}

undo() {
  local kid="$1"
  remove_if_ours "$machine_plist"
  remove_if_ours "$(kid_plist "$kid")"
  echo "Done. Quit and reopen Chrome in $kid's session to drop the policies."
}

main() {
  require_root
  local command="${1:-}"
  shift || true

  case "$command" in
    apply)
      [[ $# -eq 3 ]] || fail "usage: apply <kid> <test-site> <youtube-video-id>"
      require_valid_username "$1"
      apply "$@"
      ;;
    status)
      [[ $# -eq 1 ]] || fail "usage: status <kid>"
      require_valid_username "$1"
      status "$@"
      ;;
    undo)
      [[ $# -eq 1 ]] || fail "usage: undo <kid>"
      require_valid_username "$1"
      undo "$@"
      ;;
    *)
      fail "usage: spike.sh apply|status|undo <kid> ..."
      ;;
  esac
}

main "$@"
