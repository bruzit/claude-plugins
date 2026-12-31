# shellcheck shell=bash

# `unset` also drops an export attribute inherited from the caller.
unset SESSION VALUE VALUE_NOTE VALUE_COMMAND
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

# Leaves a masked copy of stderr in spool/work/err. Only `edit` reads stdin.
bw_run() {
  local +x out
  local rc=0
  say "\$ bw $*"
  out=$({
    [[ $1 == edit ]] || exec </dev/null
    # setsid: Ctrl-C must not reach `bw lock`; Node resets ignored signals to their default.
    # So Ctrl-C cannot stop a hanging `bw` either: hence the time limit.
    bw_env setsid --wait timeout -k 5 60 bw --nointeraction "$@" 2>&1 >&3 3>&- |
      mask_session | sanitize | { tee "$STATE/spool/work/err" 2>/dev/null; } >&"$TTY_OUT"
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

# display|line|file <reference>: one secret -> VALUE, and what to say about it -> VALUE_NOTE.
# For `display` control characters become ?. For `line` the value is exact and has none, or VALUE is empty.
# For `file` it is exact too, tabs and line breaks included, but ends with exactly one line break.
# Fails with the exit code of `bw`, or with an empty VALUE.
bw_value() {
  local ref=${2#bw:} what=item rc=0
  [[ $ref != *#totp ]] || what=totp
  # shellcheck disable=SC2034  # used in steps/
  VALUE_COMMAND="bw get $what ${ref%%#*}"
  # Signals ignored, as in snapshot_build. The x keeps line breaks at the end.
  VALUE=$(
    trap '' HUP INT QUIT TERM
    bw_run get "$what" "${ref%%#*}" | jq -Rsj --arg form "$1" --arg field "${ref#*#}" '
      (if $field == "totp" then rtrimstr("\n")
      else
        fromjson
        | if $field == "password" then .login.password
          elif $field == "notes" then .notes
          else first(.fields[] | select(.name == $field[6:]) | .value | select(. != null and . != "")) end
      end | strings | select(. != "")) as $value
      | {display: "(?![\\n\\t])\\p{Cc}", line: "\\p{Cc}", file: "\\r(?!\\n)|(?![\\n\\r\\t])\\p{Cc}"}[$form] as $control
      | (if $form == "file" then $value | [sub("(\\r?\\n)+\\z"; ""), (capture("(?<end>\\r?\\n)(\\r?\\n)*\\z").end // "\n")]
        else [$value, ""] end) as [$text, $end]
      | if $form != "display" and ($value | test($control)) then
          "the value has " + if $form == "line" then "a line break or another control character\n"
            else "a control character other than line breaks and tabs\n" end
        elif $form == "file" and ($text | test("\\S") | not) then "the value is blank\n"
        else
          ([$text | "\(length) characters" + (split("\n") | if length > 1 then " in \(length) lines" else "" end),
            (select(test("\\A\\s|\\s\\z")) | "starts or ends with a space, tab or line break"),
            (select(test($control)) | "control characters are shown as ?"),
            (select(test("[\\p{Cf}\\p{Zl}\\p{Zp}]")) | "contains invisible characters"),
            (select($form == "file" and ($value | test("\\r"))) | "has Windows line breaks (CRLF), they are kept")] | join("; ")),
          "\n", ($text | gsub($control; "?")), $end
        end
    ' 2>/dev/null
    rc=${PIPESTATUS[0]}
    printf x
    exit "$rc"
  ) || rc=$?
  VALUE=${VALUE%x}
  # shellcheck disable=SC2034  # used in steps/
  VALUE_NOTE=${VALUE%%$'\n'*}
  VALUE=${VALUE#*$'\n'}
  return "$rc"
}
