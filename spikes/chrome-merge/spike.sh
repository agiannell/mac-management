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

fail() {
  echo "error: $*" >&2
  exit 1
}

require_root() {
  [[ $EUID -eq 0 ]] || fail "run with sudo"
}

require_kid() {
  local kid="$1"
  id -u "$kid" >/dev/null 2>&1 || fail "no such user: $kid"
  [[ -d "$managed_root/$kid" ]] || fail "no managed preferences folder for $kid"
}

kid_plist() {
  echo "$managed_root/$1/com.google.Chrome.plist"
}

install_plist() {
  local json="$1" destination="$2" scratch
  scratch="$(mktemp)"
  echo "$json" | plutil -convert xml1 -o "$scratch" -
  plutil -lint "$scratch" >/dev/null
  install -m 644 -o root -g wheel "$scratch" "$destination"
  rm -f "$scratch"
  echo "wrote $destination"
}

apply() {
  local kid="$1" test_site="$2" video_id="$3"
  require_kid "$kid"

  local kid_file
  kid_file="$(kid_plist "$kid")"
  [[ ! -e "$machine_plist" ]] || fail "$machine_plist already exists; not ours, refusing to overwrite"
  [[ ! -e "$kid_file" ]] || fail "$kid_file already exists; not ours, refusing to overwrite"

  install_plist '{
    "PolicyListMultipleSourceMergeList": ["URLBlocklist", "URLAllowlist"]
  }' "$machine_plist"

  install_plist "{
    \"URLBlocklist\": [\"$test_site\", \"youtube.com\"],
    \"URLAllowlist\": [\"youtube.com/embed\", \"youtube-nocookie.com\", \"youtube.com/watch?v=$video_id\"]
  }" "$kid_file"

  echo
  echo "Applied. Quit Chrome fully in $kid's session (Cmd-Q), reopen it, and run the checks in TODO.md 0.1."
}

status() {
  local kid="$1"
  require_kid "$kid"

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

undo() {
  local kid="$1"
  require_kid "$kid"

  rm -fv "$machine_plist" "$(kid_plist "$kid")"
  echo "Undone. Quit and reopen Chrome in $kid's session to drop the policies."
}

main() {
  require_root
  local command="${1:-}"
  shift || true

  case "$command" in
    apply)
      [[ $# -eq 3 ]] || fail "usage: apply <kid> <test-site> <youtube-video-id>"
      apply "$@"
      ;;
    status)
      [[ $# -eq 1 ]] || fail "usage: status <kid>"
      status "$@"
      ;;
    undo)
      [[ $# -eq 1 ]] || fail "usage: undo <kid>"
      undo "$@"
      ;;
    *)
      fail "usage: spike.sh apply|status|undo <kid> ..."
      ;;
  esac
}

main "$@"
