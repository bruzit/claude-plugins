# shellcheck shell=bash

need_yq() {
  [[ $(yq --version 2>/dev/null) == *mikefarah/yq/*' v4.'* ]] || die 'needs yq 4 from https://github.com/mikefarah/yq'
}

yaml_to_json() {
  timeout 5 yq -p yaml -o json -I 0 "$1" - <"$2" 2>&1
}

# YAML -> JSON with every scalar as text, except `version`.
plan_json() {
  local shape problem
  need_yq
  # First the shape alone: writing the plan as JSON would expand aliases, apply merge keys and drop tags.
  # A tag shows only in the style, as `tagged` or, together with another style, as `<unknown>`.
  shape=$(yaml_to_json '{
    "styles": [... | style],
    "anchors": [... | anchor | select(. != "")],
    "keys": [.. | select(kind == "map") | keys | ((.[] | select(kind == "scalar")) tag = "!!str")]
  }' "$1") || {
    shape=$(printf %s "${shape##*$'\n'}" | sanitize)
    die "the plan is not readable as YAML: ${shape:-too much nesting}"
  }
  problem=$(printf %s "$shape" | jq -rs "$CLEAN"'
    if length != 1 then "must be one document"
    elif .[0].anchors != [] then "anchors and aliases are not allowed"
    elif .[0].styles - ["", "flow", "single", "double", "literal", "folded"] != [] then "tags are not allowed"
    elif any(.[0].keys[][]; type != "string" or . == "<<") then "keys must be text other than <<"
    else first(.[0].keys[] | group_by(.)[] | select(length > 1) | "duplicate key: \(.[0][:50] | clean)") // empty end
  ') || die 'cannot read the plan'
  [[ ! $problem ]] || die "the plan: $problem"
  yaml_to_json '(... | select(kind == "scalar")) tag = "!!str"' "$1" |
    jq -c '(objects | select(.version == "1") | .version) = 1' 2>/dev/null ||
    die 'the plan is not readable as YAML: too much nesting'
}

# Plan as JSON on stdin -> one line per broken rule.
plan_validate() {
  jq -r "$CLEAN"'
    def matches($re): type == "string" and test($re);
    def size($max): length >= 1 and length <= $max;
    def unknown($known): keys - $known | .[] | "unknown key: \(.)";
    def step:
      if type != "object" then "must be a mapping"
      elif .op != "bw-show" then "unknown op"
      else
        unknown(["id", "op", "from"]),
        (select(.from | matches("\\Abw:[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}#(password|totp|notes|field:.+)\\z") | not)
          | "from must be bw:<id># and password, totp, notes or field:<name>")
      end,
      (objects | select(.id | matches("\\A[a-z][a-z0-9_]{0,30}\\z") | not) | "id must match ^[a-z][a-z0-9_]{0,30}$");
    def rules:
      if type != "object" then "the plan must be a mapping"
      else
        (select(any(.. | strings, (objects | keys[]); test(hidden))) | "control or invisible character, such as a line break, in a text"),
        unknown(["version", "title", "reason", "steps"]),
        (select(.version != 1) | "version: must be 1"),
        (select(.title | type == "string" and size(120) | not) | "title: must have 1 to 120 characters"),
        (select(has("reason") and (.reason | type == "string" and size(200) | not)) | "reason: must have 1 to 200 characters"),
        if .steps | type == "array" and size(50) then
          (.steps | to_entries[] | "step \(.key + 1): " + (.value | step)),
          (.steps | map(objects.id | strings) | group_by(.)[] | select(length > 1) | "id \(.[0]): used more than once")
        else "steps: must be a list of 1 to 50" end
      end;
    limit(20; rules) | .[:200] | clean
  '
}

submit() {
  local plan rules sha id
  [[ -f $1 ]] || die 'the plan is not a regular file'
  mkdir -p "$STATE/spool/pending" "$STATE/spool/state"
  chmod 700 "$STATE"
  WORK=$(mktemp -d "$STATE/spool/submit.XXXXXX")
  trap 'rm -rf "$WORK"' EXIT
  # From here on only the copy counts.
  head -c 65537 -- "$1" >"$WORK/plan" || die 'cannot read the plan'
  (($(stat -c %s "$WORK/plan") <= 65536)) || die 'the plan is larger than 64 KiB'

  plan=$(plan_json "$WORK/plan") || exit 1
  rules=$(printf %s "$plan" | plan_validate) || die 'cannot check the plan'
  [[ ! $rules ]] || die "the plan is not valid:"$'\n'"$rules"

  sha=$(sha256sum <"$WORK/plan")
  printf -v id %08x "$SRANDOM"
  printf %s "$plan" | jq -c --arg id "$id" --arg sha "${sha%% *}" --arg pid "$PPID" --arg cwd "$PWD" '{
    id: $id, state: "pending", reason: null, comment: null, sha256: $sha,
    submitted: (now | floor | todate), finished: null, claimed: {pid: ($pid | tonumber), cwd: $cwd},
    steps: [.steps[] | {id, op, state: "pending"}]
  }' >"$WORK/state"
  # ln, unlike mv, never replaces a file.
  ln "$WORK/state" "$STATE/spool/state/$id.json" || die 'cannot store the plan, submit it again'
  ln "$WORK/plan" "$STATE/spool/pending/$id.yaml" || {
    rm "$STATE/spool/state/$id.json"
    die 'cannot store the plan, submit it again'
  }
  printf '%s\n' "$id"
  serve_running || echo 'countersign: serve is not running, the plan waits for it' >&2
}

# State files -> one line of JSON per plan, oldest first.
state_read() {
  jq -cs "$CLEAN"'
    map(if .state == "pending" and now - (.submitted | fromdate) > 86400
      then .state = "closed" | .reason = "expired" else . end)
    | sort_by(.submitted)[] | walk(if type == "string" then clean else . end)
  ' "$@" || die 'cannot read the state'
}

status_all() {
  local files
  shopt -s nullglob
  files=("$STATE"/spool/state/*.json)
  ((${#files[@]} == 0)) || state_read "${files[@]}" | jq -c 'select(now - (.submitted | fromdate) < 7 * 86400)'
}

# <id> [<seconds to wait>], 0 = until decided
status() {
  local file=$STATE/spool/state/$1.json out phase
  [[ $1 =~ ^[0-9a-f]{8}$ ]] || die 'not a plan ID'
  [[ ${2-0} =~ ^(0|[1-9][0-9]{0,5})$ ]] || die '--wait takes seconds, 0 = until decided'
  SECONDS=0
  while :; do
    [[ -f $file ]] || die 'no such plan'
    out=$(state_read "$file") || exit 1
    phase=$(printf %s "$out" | jq -r .state)
    [[ $phase == pending || $phase == applying ]] || break
    [[ ${2-} == 0 ]] || ((SECONDS < ${2:-0})) || break
    sleep 1
  done
  printf '%s\n' "$out"
  case $phase in
    done) ;;
    pending | applying) exit 10 ;;
    failed) exit 11 ;;
    closed) exit 12 ;;
    *) die 'unknown state' ;;
  esac
}
