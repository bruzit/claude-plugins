# shellcheck shell=bash
# shellcheck disable=SC2016  # jq filters

SHOWN=
APPLYING=
END=
RECORD=
declare -A HANDLED=()

# Signals stay ignored from here on: a second one would skip the lock.
quit() {
  trap '' HUP INT QUIT TERM
  # A signal during `read -t` leaves its timer armed, and Bash crashes when that expires later: a new `read -t` clears it.
  read -r -t 1 _ </dev/null || :
  exit "$1"
}

cleanup() {
  local rc=$?
  trap '' HUP INT QUIT TERM
  value_hide
  if ! snapshot_delete; then
    say 'The snapshot could not be deleted.'
    rc=1
  fi
  if ! bw_lock; then
    [[ ! $SESSION ]] || say 'bw lock failed. The session key is gone with this process.'
    rc=1
  fi
  [[ ! $APPLYING ]] || plan_close interrupted
  RECORD=
  [[ ! $LOCK_DUE ]] || audit lock || :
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

value_hide() {
  [[ ! $SHOWN ]] || tty_print '\e[2J\e[?1049l'
  unset VALUE
  SHOWN=
}

# Throws away what was typed so far, also a line without its end: with -n `read` takes the terminal out of line mode.
# Waits until a key held down is released.
drain() {
  while IFS= read -r -s -n 1 -t 0.05 -u "$TTY_IN" _; do :; done
}

# Private copy of a file of the spool, where anything can lie; not over 64 KiB.
take() {
  [[ -f $1 && ! -L $1 ]] && timeout 5 head -c 65537 -- "$1" >"$2" && (($(stat -c %s "$2") <= 65536))
} 2>/dev/null

# State file of a plan -> RECORD, as of now: a waiting plan over 24 h old is closed.
record_load() {
  RECORD=
  take "$STATE/spool/state/$1.json" "$STATE/spool/work/state" &&
    RECORD=$(state_read "$STATE/spool/work/state" 2>/dev/null | jq -cse --arg id "$1" '
      select(length == 1)[0] | select(.state | type == "string")
      | .id = $id | .claimed |= ((objects | {pid, cwd}) // {}) | .sha256 |= ((strings | select(test("\\A[0-9a-f]{64}\\z"))) // null)
    ' 2>/dev/null)
}

# <jq filter> [<jq options>]: changes RECORD and its file. The temporary name is one that `status` does not read.
record() {
  local new
  if ! { new=$(printf %s "$RECORD" | jq -c "${@:2}" "$1") && printf '%s\n' "$new" >"$STATE/spool/work/new" &&
    mv -fT "$STATE/spool/work/new" "$STATE/spool/state/$(record_get .id).json"; }; then
    say 'The state of the plan cannot be written.'
    return 1
  fi
  RECORD=$new
}

record_get() {
  printf %s "$RECORD" | jq -r "$1"
}

plan_drop() {
  rm -rf "$STATE/spool/pending/$(record_get .id).yaml"
}

# <reason> [<comment>]
plan_close() {
  APPLYING=
  record '.state = "closed" | .reason = $reason | .comment = (($comment | select(. != "")) // null)
    | .finished = (now | floor | todate)' --arg reason "$1" --arg comment "${2-}" || return 1
  plan_drop
  if [[ $1 == rejected ]]; then audit rejected; else audit closed; fi
  say "Plan $(record_get .id) closed: $1"
}

# What a killed `serve` or `submit` left behind.
spool_tidy() {
  local file id phase
  rm -rf "$STATE/spool/work"
  mkdir -p "$STATE"/spool/{pending,state,work}
  find "$STATE/spool/pending" "$STATE/spool/state" -mindepth 1 -mtime +6 -delete 2>/dev/null || :
  find "$STATE/spool" -maxdepth 1 -name 'submit.*' -mmin +60 -exec rm -rf {} + 2>/dev/null || :
  for file in "$STATE"/spool/state/*.json; do
    id=${file##*/}
    id=${id%.json}
    { [[ $id =~ ^[0-9a-f]{8}$ ]] && record_load "$id"; } || continue
    # `submit` writes the state before the plan.
    phase=$(record_get 'if .state == "pending" and now - (.submitted | fromdate) > 60 then "old" else .state end')
    if [[ $phase == applying ]]; then
      plan_close interrupted || :
    elif [[ $phase == old && ! -e $STATE/spool/pending/$id.yaml ]]; then
      plan_close invalid || :
    fi
  done
  RECORD=
}

# Plan on stdin -> one line per step: what it shows. Fails when an entry is gone or a field not set.
plan_targets() {
  jq -r --slurpfile snapshot "$STATE/snapshot.json" "$CLEAN"'
    def short: clean | if length > 80 then .[:60] + "…" + .[-19:] else . end;
    .steps[] | (.from | capture("\\Abw:(?<id>[^#]+)#(?<field>.+)\\z")) as $ref
    | first($snapshot[0].items[] | select(.id == $ref.id)) // error("gone")
    | (if $ref.field | startswith("field:") then
        ([.fields[]? | select(.name == $ref.field[6:] and (.set or (.value // "") != ""))] | length) as $count
        | if $count == 0 then error("not set") else "field \($ref.field[6:] | short | tojson)" end
        + if $count > 1 then " (the first of \($count))" else "" end
      elif .[$ref.field].set then {password: "password", totp: "current TOTP code", notes: "note"}[$ref.field]
      else error("not set") end) as $what
    | "the \($what) of Bitwarden \([.folder, .name] | map(values | short) | join("/") | tojson)"
  ' 2>/dev/null
}

# <plan> <columns> <target…>: the text to decide on. Every line is cut to the width of the terminal here,
# so that text of the plan or the vault never starts a line.
review_text() {
  printf '%s\n' "$RECORD" "$1" | jq -r --arg columns "$2" --arg home "$HOME" "$CLEAN"'
    def wrap($first; $next):
      reduce explode[] as $c ({lines: [], line: $first, width: ($first | length)};
        (if $c >= 4352 then 2 else 1 end) as $w
        | if .width + $w >= ($columns | tonumber) then .lines += [.line] | .line = $next | .width = ($next | length) else . end
        | .line += ([$c] | implode) | .width += $w)
      | (.lines + [.line])[];
    . as $record | input as $plan
    | ($record.claimed.cwd | tostring | if startswith($home + "/") then "~" + .[($home | length):] else . end
        | clean | .[:200] | tojson | "pid \($record.claimed.pid | tostring | clean | .[:10]) · \(.)"
        | wrap("Plan \($record.id)  sha256 \($record.sha256[:12])  claimed: "; "  claimed: ")),
      ($plan.title | tojson | wrap("claimed title: "; "  claimed title: ")),
      ($plan.reason // empty | tojson | wrap("claimed reason: "; "  claimed reason: ")),
      ($ARGS.positional[] | "Shows you \(.)." | wrap(""; "    ")),
      ($ARGS.positional | length | if . == 1 then "The agent does not get it."
        else "These are \(.) secrets, shown one after the other. The agent does not get them." end | wrap(""; "    "))
  ' --args -- "${@:3}"
}

# <step as JSON> <target>
step_show() {
  local ref id field what=item rc=0
  ref=$(printf %s "$1" | jq -r '.from[3:]') || return 1
  id=${ref%%#*} field=${ref#*#}
  [[ $field != totp ]] || what=totp
  bw_value "$what" "$id" "$field" || rc=$?
  if [[ $rc == 0 && ! $VALUE ]]; then
    echo 'no readable value' >"$STATE/spool/work/err"
  elif [[ $rc == 0 ]] && ! audit revealed "$1" 'done'; then
    echo 'the audit log cannot be written' >"$STATE/spool/work/err"
  elif [[ $rc == 0 ]]; then
    drain
    SHOWN=1
    tty_print '\e[?1049h\e[H\e[2J%s\n\n%s\n\n%s\nany key hides it' "$2" "$VALUE" "$VALUE_NOTE"
    IFS= read -r -s -n 1 -u "$TTY_IN" _ || quit 1
    value_hide
    drain
    return
  fi
  value_hide
  record '(first(.steps[] | select(.state == "pending"))) |= (.state = "failed" | .error = {command: ("bw get " + $what),
      exit: ($rc | tonumber), stderr: ($err | .[:2000] | split("\n") | map(select(. != "") | ltrimstr("  err    ")))})' \
    --arg what "$what $id" --arg rc "$rc" --rawfile err "$STATE/spool/work/err" || :
  return 1
}

# <plan> <target…>
plan_apply() {
  local steps n outcome='done'
  mapfile -t steps < <(printf %s "$1" | jq -c '.steps[]')
  APPLYING=1
  if ! { audit approved && record '.state = "applying"'; }; then
    APPLYING=
    say 'Not run.'
    return
  fi
  plan_drop
  for n in "${!steps[@]}"; do
    step_show "${steps[n]}" "${*:n+2:1}" || {
      outcome=failed
      break
    }
    record 'first(.steps[] | select(.state == "pending")).state = "done"' || :
  done
  record '.state = $state | .finished = (now | floor | todate) | (.steps[] | select(.state == "pending")).state = "skipped"' \
    --arg state "$outcome" || :
  APPLYING=
  if [[ $outcome == failed ]]; then audit failed "${steps[n]}" failed; else audit 'done'; fi || :
  say "Plan $(record_get .id) $outcome."
}

# The oldest waiting plan not handled yet -> NEXT
plan_next() {
  local file id
  NEXT=
  for file in "$STATE"/spool/pending/*.yaml; do
    id=${file##*/}
    id=${id%.yaml}
    [[ $id =~ ^[0-9a-f]{8}$ && ! ${HANDLED[$id]-} ]] || continue
    [[ $NEXT && ! $file -ot $STATE/spool/pending/$NEXT.yaml ]] || NEXT=$id
  done
}

plan_review() {
  local file=$STATE/spool/work/plan plan rules sha targets text columns answer comment
  HANDLED[$1]=1
  # Else a full disk or a deleted directory would look like a broken plan.
  if ! { mkdir -p "$STATE/spool/work" && echo >"$STATE/spool/work/state"; } 2>/dev/null; then
    say "The spool cannot be written. Plan $1 stays waiting, l tries again."
    return
  fi
  if ! record_load "$1"; then
    RECORD="{\"id\":\"$1\",\"reason\":\"invalid\"}"
    rm -rf "$STATE/spool/state/$1.json"
    plan_drop
    audit closed
    say "Plan $1 dropped: no readable state file."
    return
  fi
  case $(record_get '.reason // .state') in
    pending) ;;
    expired) plan_close expired; return ;;
    *) plan_drop; return ;;
  esac
  # From here on only the copy counts, and it is parsed only once.
  if ! { take "$STATE/spool/pending/$1.yaml" "$file" && sha=$(sha256sum <"$file") &&
    [[ ${sha%% *} == "$(record_get .sha256)" ]] && plan=$(plan_json "$file" 2>/dev/null) &&
    rules=$(printf %s "$plan" | plan_validate) && [[ ! $rules ]] &&
    RECORD=$(printf '%s\n' "$RECORD" "$plan" | jq -c '.steps = [input.steps[] | {id, op, state: "pending"}]'); }; then
    plan_close invalid
    return
  fi
  if ! snapshot_build; then
    snapshot_delete
    plan_close not-ready
    say 'Bitwarden cannot be read: no list for sessions until the next plan or a restart.'
    return
  fi
  if ! targets=$(printf %s "$plan" | plan_targets); then
    plan_close stale
    return
  fi
  mapfile -t targets < <(printf '%s\n' "$targets")
  columns=$(stty size <&"$TTY_IN" 2>/dev/null) || :
  columns=${columns#* }
  ((${columns:-0} >= 20)) || columns=80
  { text=$(review_text "$plan" "$columns" "${targets[@]}") && audit opened; } || return
  say "$text"
  drain
  tty_print 'Apply? [y/N/r(eject with comment)] \a'
  if ! IFS= read -r -u "$TTY_IN" answer; then
    END=1
    return
  fi
  case $answer in
    y)
      if [[ $(printf %s "$RECORD" | state_read | jq -r .state) == pending ]]; then
        plan_apply "$plan" "${targets[@]}"
      else
        plan_close expired
      fi
      ;;
    r)
      tty_print 'Comment for the agent: '
      if ! IFS= read -r -u "$TTY_IN" comment; then
        END=1
        return
      fi
      plan_close rejected "$(printf %s "$comment" | sanitize)"
      ;;
    *) say "Plan $1 stays waiting, l shows it again." ;;
  esac
}

serve() {
  local +x line part=
  local rc
  [[ $SELF != "$(readlink -m ~/.claude/plugins)"/* ]] ||
    die 'serve runs only from your own checkout, not from ~/.claude/plugins'
  need_yq

  mkdir -p "$STATE/bw"
  chmod 700 "$STATE" "$STATE/bw"
  exec {LOCK}>"$STATE/serve.lock"
  flock -w 1 "$LOCK" || die 'already running'
  snapshot_delete || die 'cannot delete the old snapshot'
  # shellcheck disable=SC2034  # TTY_OUT is used in the other files
  {
    exec {TTY_IN}<"${COUNTERSIGN_TTY_IN:-/dev/tty}" {TTY_OUT}>"${COUNTERSIGN_TTY_OUT:-/dev/tty}"
  } 2>/dev/null || die 'no terminal'

  # Ctrl-Z would leave the vault open, and a shown value on the screen.
  trap '' PIPE TSTP
  trap cleanup EXIT
  trap 'quit 129' HUP
  trap 'quit 130' INT
  trap 'quit 131' QUIT
  trap 'quit 143' TERM

  audit_start || die 'cannot write the audit log'
  spool_tidy
  bw_unlock || die 'Bitwarden is not unlocked'
  audit unlock || :
  snapshot_build || die 'cannot read Bitwarden'
  say 'Unlocked. q lock and quit, l show waiting plans again'
  while [[ ! $END ]]; do
    plan_next
    if [[ $NEXT ]]; then
      # In a condition `set -e` is off: no plan can end `serve`.
      plan_review "$NEXT" || :
      RECORD=
      part=
      continue
    fi
    rc=0
    IFS= read -r -t 2 -u "$TTY_IN" line || rc=$?
    # After a timeout `line` holds what came without a line break.
    part+=$line
    ((rc <= 128)) || continue
    ((rc == 0)) || break
    case $part in
      q) break ;;
      l) HANDLED=() ;;
    esac
    part=
  done
  quit 0
}
