# shellcheck shell=bash

# `unset` also drops an export attribute inherited from the caller.
unset SESSION
SESSION=
LOCK_DUE=

# Runs a command with the environment of `bw`, exported in this subshell only.
bw_env() (
  [[ ! $SESSION ]] || export BW_SESSION=$SESSION
  export BITWARDENCLI_APPDATA_DIR=$STATE/bw
  exec "$@"
)

mask_session() {
  local line
  while IFS= read -r line || [[ $line ]]; do
    [[ ! $SESSION ]] || line=${line//"$SESSION"/‹session key›}
    printf '  err    %s\n' "$line" || :
  done
}

bw_run() {
  local +x out
  local rc=0
  say "\$ bw $*"
  out=$({
    # setsid: Ctrl-C must not reach `bw lock`; Node resets ignored signals to their default.
    # So Ctrl-C cannot stop a hanging `bw` either: hence the time limit.
    bw_env setsid --wait timeout -k 5 60 bw --nointeraction "$@" 2>&1 >&3 3>&- </dev/null |
      mask_session | sanitize >&"$TTY_OUT"
    exit "${PIPESTATUS[0]}"
  } 3>&1) || rc=$?
  if [[ $out ]]; then
    case $1 in
      status | sync | lock) say "  out    $out" ;;
      *) say '  out    ‹secret output›' ;;
    esac
  fi
  say "  exit   $rc"
  printf '%s\n' "$out" 2>/dev/null || return 1
  return "$rc"
}

# Login and unlock prompt on stderr, so it goes to the terminal unmasked; `--raw` leaves only the key on stdout.
bw_unlock() {
  local command status rc=0
  status=$(bw_run status | jq -r .status 2>/dev/null) || return 1
  case $status in
    unauthenticated) command=login ;;
    locked) command=unlock ;;
    *) return 1 ;;
  esac
  say "\$ bw $command --raw"
  # Also after a failure: `bw login` can fail with the vault already open.
  LOCK_DUE=1
  SESSION=$(bw_env bw "$command" --raw <&"$TTY_IN" 2>&"$TTY_OUT") || rc=$?
  [[ ! $SESSION ]] || say '  out    ‹secret output›'
  say "  exit   $rc"
  [[ $rc == 0 && $SESSION && $SESSION != *[[:space:]]* ]]
}

bw_lock() {
  [[ $LOCK_DUE ]] || return 0
  bw_run lock >/dev/null
}
