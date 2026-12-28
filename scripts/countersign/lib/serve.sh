# shellcheck shell=bash

# Signals stay ignored from here on: a second one would skip the lock.
quit() {
  trap '' HUP INT QUIT TERM
  exit "$1"
}

cleanup() {
  local rc=$?
  trap '' HUP INT QUIT TERM
  if ! snapshot_delete; then
    say 'The snapshot could not be deleted.'
    rc=1
  fi
  if ! bw_lock; then
    [[ ! $SESSION ]] || say 'bw lock failed. The session key is gone with this process.'
    rc=1
  fi
  exit "$rc"
}

# A shared lock, held only for a moment: `serve` waits for it.
serve_running() {
  local lock rc=0
  { exec {lock}<"$STATE/serve.lock"; } 2>/dev/null || return 1
  flock -sn "$lock" || rc=$?
  exec {lock}<&-
  [[ $rc == 1 ]]
}

serve() {
  local +x line
  [[ $SELF != "$(readlink -m ~/.claude/plugins)"/* ]] ||
    die 'serve runs only from your own checkout, not from ~/.claude/plugins'

  mkdir -p "$STATE/bw"
  chmod 700 "$STATE" "$STATE/bw"
  exec {LOCK}>"$STATE/serve.lock"
  flock -w 1 "$LOCK" || die 'already running'
  snapshot_delete || die 'cannot delete the old snapshot'
  # shellcheck disable=SC2034  # TTY_OUT is used in the other files
  {
    exec {TTY_IN}<"${COUNTERSIGN_TTY_IN:-/dev/tty}" {TTY_OUT}>"${COUNTERSIGN_TTY_OUT:-/dev/tty}"
  } 2>/dev/null || die 'no terminal'

  trap '' PIPE
  trap cleanup EXIT
  trap 'quit 129' HUP
  trap 'quit 130' INT
  trap 'quit 131' QUIT
  trap 'quit 143' TERM

  bw_unlock || die 'Bitwarden is not unlocked'
  snapshot_build || die 'cannot read Bitwarden'
  say 'Unlocked. q lock and quit'
  while IFS= read -r -u "$TTY_IN" line && [[ $line != q ]]; do :; done
  quit 0
}
