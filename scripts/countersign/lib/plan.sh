# shellcheck shell=bash

need_yq() {
  [[ $(yq --version 2>/dev/null) == *mikefarah/yq/*' v4.'* ]] || die 'needs yq 4 from https://github.com/mikefarah/yq'
}

yaml_to_json() {
  timeout 5 yq -p yaml -o json -I 0 "$1" - <"$2" 2>&1
}

# jq: the steps of a plan as they start in its state file.
STATE_STEPS='def state_steps: .steps | map({id, op, state: "pending"}
  + if .path then {path} else {} end + if .target then {target} else {} end
  + if .values then {keys: (.values | keys_unsorted)} else {} end);'

# <file> <its name in messages>: YAML -> JSON with every scalar as text, except `version: 1`.
yaml_read() {
  local shape problem
  need_yq
  # First the shape alone: writing it as JSON would expand aliases, apply merge keys and drop tags.
  # A tag shows only in the style, as `tagged` or, together with another style, as `<unknown>`.
  shape=$(yaml_to_json '{
    "styles": [... | style],
    "anchors": [... | anchor | select(. != "")],
    "keys": [.. | select(kind == "map") | keys | ((.[] | select(kind == "scalar")) tag = "!!str")]
  }' "$1") || {
    shape=$(printf %s "${shape##*$'\n'}" | sanitize)
    die "$2 is not readable as YAML: ${shape:-too much nesting}"
  }
  problem=$(printf %s "$shape" | jq -rs "$CLEAN"'
    if length != 1 then "must be one document"
    elif .[0].anchors != [] then "anchors and aliases are not allowed"
    elif .[0].styles - ["", "flow", "single", "double", "literal", "folded"] != [] then "tags are not allowed"
    elif any(.[0].keys[][]; type != "string" or . == "<<") then "keys must be text other than <<"
    else first(.[0].keys[] | group_by(.)[] | select(length > 1) | "duplicate key: \(.[0][:50] | clean)") // empty end
  ') || die "cannot read $2"
  [[ ! $problem ]] || die "$2: $problem"
  yaml_to_json '(... | select(kind == "scalar")) tag = "!!str"' "$1" |
    jq -c '(objects | select(.version == "1") | .version) = 1' 2>/dev/null ||
    die "$2 is not readable as YAML: too much nesting"
}

# Plan as JSON on stdin -> one line per broken rule.
plan_validate() {
  jq -r "$CLEAN"'
    def matches($re): type == "string" and test($re);
    def size($max): length >= 1 and length <= $max;
    def unknown($known): keys - $known | .[] | "unknown key: \(.)";
    def entry: "\\Abw:[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}";
    def reference: matches(entry + "#(password|totp|notes|field:.+)\\z");
    def from_rule: "from must be bw:<id># and password, totp, notes or field:<name>";
    def value:
      if type != "object" or (keys != ["from"] and keys != ["literal"]) then "must have either from or literal"
      elif has("from") then select(.from | reference | not) | from_rule
      else .literal | if type != "string" then "literal must be a text"
        elif length > 1000 then "literal must have at most 1000 characters" else empty end end;
    def path_rule:
      select(.path | matches("\\A(/(?!\\.{1,2}(/|\\z))[^/*?\\[\\]\\\\\"]+)+\\z") | not)
      | "path must be absolute, without . and .. as a part and without * ? [ ] \" and backslash";
    def words: type == "string" and size(1000) and test("\\S");
    def text_rule: "must be a text of 1 to 1000 characters";
    def group($lists; $maps):
      type == "object" and . != {} and (keys - $lists - $maps == []) and all(to_entries[];
        .key as $key | .value | type == (if $key | IN($lists[]) then "array" else "object" end)
          and length > 0 and all(.[], (objects | keys[]); words));
    def uris_rule:
      if group(["add", "remove"]; ["replace", "match"]) | not then
        "uris must have add or remove, each a list, or replace or match, each a mapping"
      else
        [.add[]?, .replace[]?] as $new
        | (select(any($new[]; test("\\A[a-z][a-z0-9+.-]*://([A-Za-z0-9._-]+|\\[[0-9A-Fa-f:.]+\\])(:[0-9]{1,5})?(/[A-Za-z0-9._~!$&()*+,;=:@%/-]*)?\\z") | not))
            | "uris: a new URL must be <scheme>://<host>[:<port>][/<path>] in ASCII, without login, query and fragment"),
          (select(any(.match[]?; IN("default", "base domain", "host", "exact", "never") | not))
            | "uris: match must be default, base domain, host, exact or never"),
          ($new + [.remove[]?, (.replace, .match | objects | keys[])] | select(length != (unique | length))
            | "uris: a URL is named more than once")
      end;
    def step:
      if type != "object" then "must be a mapping"
      elif .op == "bw-show" then
        unknown(["id", "op", "from"]),
        (select(.from | reference | not) | from_rule)
      elif .op == "bw-edit" then
        unknown(["id", "op", "target", "rev", "name", "username", "uris", "fields"]),
        (select(.target | matches(entry + "\\z") | not) | "target must be bw:<id>"),
        (select(.rev | matches("\\A[0-9]{4}(-[0-9]{2}){2}T[0-9]{2}(:[0-9]{2}){2}[.][0-9]{3}Z\\z") | not)
          | "rev must be the revision that `countersign bw show` prints"),
        (select(has("name") or has("username") or has("uris") or has("fields") | not) | "must change name, username, uris or fields"),
        (select(has("name") and (.name | words | not)) | "name \(text_rule)"),
        (select(has("username") and (.username | words | not)) | "username \(text_rule)"),
        (select(has("uris")) | .uris | uris_rule),
        (select(has("fields") and (.fields | group([]; ["set", "add"]) | not))
          | "fields must have set or add, each a mapping of names to texts of 1 to 1000 characters")
      elif .op == "env-write" then
        unknown(["id", "op", "path", "values"]),
        path_rule,
        if .values | type == "object" and length > 0 then
          .values | to_entries[]
          | (select(.key | test("\\A[A-Za-z_][A-Za-z0-9_]*\\z") | not) | "\(.key[:50]): not a name for a variable"),
            "\(.key[:50]): " + (.value | value)
        else "values must be a mapping of names to from or literal" end
      elif .op == "file-write" then
        unknown(["id", "op", "path", "from"]),
        path_rule,
        (select(.from | reference | not) | from_rule)
      else "unknown op, must be bw-edit, bw-show, env-write or file-write" end,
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
          (.steps | map(objects.id | strings) | group_by(.)[] | select(length > 1) | "id \(.[0]): used more than once"),
          (.steps | map(objects.target | strings) | group_by(.)[] | select(length > 1) | "target \(.[0]): used more than once"),
          (.steps | map(objects.path | strings) | group_by(.)[] | select(length > 1) | "path \(.[0]): used more than once")
        else "steps: must be a list of 1 to 50" end
      end;
    limit(20; rules) | .[:200] | clean
  '
}

submit() {
  local plan rules sha id targets target reason
  [[ -f $1 ]] || die 'the plan is not a regular file'
  mkdir -p "$STATE/spool/pending" "$STATE/spool/state"
  chmod 700 "$STATE"
  WORK=$(mktemp -d "$STATE/spool/submit.XXXXXX")
  trap 'rm -rf "$WORK"' EXIT
  # From here on only the copy counts.
  head -c 65537 -- "$1" >"$WORK/plan" || die 'cannot read the plan'
  (($(stat -c %s "$WORK/plan") <= 65536)) || die 'the plan is larger than 64 KiB'

  plan=$(yaml_read "$WORK/plan" 'the plan') || exit 1
  rules=$(printf %s "$plan" | plan_validate) || die 'cannot check the plan'
  [[ ! $rules ]] || die "the plan is not valid:"$'\n'"$rules"
  mapfile -t targets < <(printf %s "$plan" | jq -r '.steps[] | select(.path) | "\(.op) \(.path)"')
  if ((${#targets[@]} > 0)); then
    # shellcheck disable=SC2153  # set by config_read
    config_read "$WORK/config" || die "$PROBLEM"
    for target in "${targets[@]}"; do
      reason=$(target_enter "${target%% *}" "${target#* }") || die "${target#* }: $reason"
    done
  fi

  sha=$(sha256sum <"$WORK/plan")
  printf -v id %08x "$SRANDOM"
  printf %s "$plan" | jq -c --arg id "$id" --arg sha "${sha%% *}" --arg pid "$PPID" --arg cwd "$PWD" "$STATE_STEPS"'{
    id: $id, state: "pending", reason: null, comment: null, sha256: $sha,
    submitted: (now | floor | todate), finished: null, claimed: {pid: ($pid | tonumber), cwd: $cwd},
    steps: state_steps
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
