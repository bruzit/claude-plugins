# shellcheck shell=bash

# jq -s: the entry as `bw get item` prints it -> two lines. First `ok`, `stale` or `not-ready`; then what is wrong,
# or by $form the lines of the review as JSON or the changed entry in base64.
# shellcheck disable=SC2016
EDIT='
  ($step.uris.replace // {}) as $replace | ($step.uris.remove // []) as $remove | ($step.uris.add // []) as $add
  | ($step.uris.match // {}) as $match | ($step.fields.set // {}) as $set | ($step.fields.add // {}) as $new
  | def uris($uri): [.login.uris[]? | select(.uri == $uri)];
    def fields($name): [.fields[]? | select(.name == $name)];
    def shown: if . == null or . == "" then "none" else clean | tojson end;
    def problems:
      (select(.type != 1) | "the entry is not a login"),
      (select($step.name == .name) | "name is already so"),
      (select($step.username != null and $step.username == .login.username) | "username is already so"),
      ((($replace, $match | keys_unsorted[]), $remove[]) as $old | (uris($old) | length) as $count
        | if $count == 1 then select($match[$old] == (uris($old)[0].match | match_name)) | "match is already so: \($old)"
          elif $count > 1 then "the entry has this URL \($count) times: \($old)"
          elif any(.login.uris[]?.uri | strings; url == $old) then
            "this URL has a login, query or fragment that the list leaves out, only the user can change it: \($old)"
          else "no such URL: \($old)" end),
      (($replace[], $add[]) as $uri | select(uris($uri) != []) | "the entry already has the URL \($uri)"),
      (($set | keys_unsorted[]) as $name | fields($name)
        | if length == 0 then "no such field: \($name)"
          elif length > 1 then "more than one field: \($name)"
          elif .[0].type != 0 then "not a text field: \($name)"
          elif .[0].value == $set[$name] then "field is already so: \($name)"
          else empty end),
      (($new | keys_unsorted[]) as $name | select(fields($name) != []) | "the entry already has a field: \($name)");
    def warnings:
      (select(startswith("https://") | not) | "! \(tojson) is not https"),
      (select(test("//([^/]*[.])?xn--"; "i")) | "! \(tojson) has a name in Punycode (xn--), which can be a lookalike");
    # From narrow to wide. How wide `regular expression` is, nobody can tell.
    def widening($uri; $from; $to):
      ["never", "exact", "starts with", "host", "base domain"] as $order | ($order | index($to)) as $rank
      | "! \($uri | tojson) can be filled in on more pages" as $text
      | if $to == "default" then "\($text): match by your default setting instead of \($from)"
        elif $from == "default" then
          select($rank > 0) | "\($text) if your default is \($order[:$rank] | join(", ") | sub(", (?<last>[^,]+)$"; " or \(.last)")): match \($to)"
        else select($rank > ($order | index($from) // 0)) | "\($text): match \($to) instead of \($from)" end;
    def foreign: strings | select(test("[^\\x00-\\x7F]"));
    def review:
      (select($step.name) | "name: \(.name | shown) -> \($step.name | tojson)"),
      (select($step.username) | "username: \(.login.username | shown) -> \($step.username | tojson)"),
      (($replace | to_entries[]) as {key: $old, value: $uri}
        | "URL: \($old | tojson) -> \($uri | tojson)",
          (uris($old)[0].match | match_name | select(. != "default")
            | "! \($uri | tojson) keeps the match rule of the old URL: \(.)"),
          ($uri | warnings)),
      (($match | to_entries[]) as {key: $uri, value: $to} | uris($uri)[0].match | match_name as $from
        | ([$from, $to] | map(if . == "default" then "default (your setting)" else . end)
            | "match of URL \($uri | tojson): \(.[0]) -> \(.[1])"), widening($uri; $from; $to)),
      ($remove[] | "URL removed: \(tojson)"),
      ($add[] | "URL added: \(tojson)", warnings),
      (($set | to_entries[]) as {key: $name, value: $text}
        | "field \($name | tojson): \(fields($name)[0].value | shown) -> \($text | tojson)"),
      ($new | to_entries[] | "field \(.key | tojson) added: \(.value | tojson)"),
      # Without the texts, so that long ones do not push the URLs away from the question.
      ([($step.name | foreign | "name"), ($step.username | foreign | "username"),
          ([$set[], ($new | to_entries[] | .key + .value) | foreign] | select(. != []) | "fields (\(length))")]
        | select(. != []) | "! not only ASCII, look for lookalikes: \(join(", "))");
    def changed:
      if $step.name then .name = $step.name else . end
      | if $step.username then .login.username = $step.username else . end
      | if $step.uris then
          .login.uris = [(.login.uris[]? | select(.uri | IN($remove[]) | not)
              | if .uri | type == "string" and $replace[.] != null then .uri = $replace[.uri] else . end
              | if .uri | type == "string" and $match[.] != null then
                  .match = {"base domain": 0, host: 1, exact: 3, never: 5}[$match[.uri]] else . end),
            ($add[] | {match: null, uri: .})]
        else . end
      | if $set != {} then
          .fields |= map(if .name | type == "string" and $set[.] != null then .value = $set[.name] else . end)
        else . end
      | if $new != {} then .fields += ($new | to_entries | map({name: .key, value, type: 0, linkedId: null})) else . end;
    select(length == 1)[0] | objects
    | if .deletedDate != null then "stale", "the entry is in the trash"
      elif .revisionDate != $step.rev then "stale", "the entry changed, its revision is now \(.revisionDate)"
      else (first(problems) | "not-ready", .) // ("ok", if $form == "review" then [review] else changed | @base64 end) end'

# review|write <step as JSON>: VALUE -> the lines of the review as JSON, or the changed entry in base64.
# Fails with the exit code of `bw`, or with an empty VALUE. Then PROBLEM says why, and REASON is `stale` when the
# entry is not as the plan saw it.
bw_edit_read() {
  local id stages rc=0
  id=$(printf %s "$2" | jq -r '.target[3:]') || return 1
  VALUE_COMMAND="bw get item $id"
  PROBLEM='the entry cannot be read'
  # Signals ignored, as in snapshot_build.
  VALUE=$(
    trap '' HUP INT QUIT TERM
    bw_run get item "$id" | jq -rsc --arg form "$1" --argjson step "$2" "$CLEAN$URL$MATCH$EDIT" 2>/dev/null
    stages=("${PIPESTATUS[@]}")
    # What a killed `jq` left could be half an entry.
    [[ ${stages[1]} == 0 ]] || printf '\nbroken'
    exit "${stages[0]}"
  ) || rc=$?
  case $VALUE in
    *$'\nbroken') ;;
    $'ok\n'*)
      VALUE=${VALUE#*$'\n'}
      return "$rc"
      ;;
    $'stale\n'*)
      PROBLEM=${VALUE#*$'\n'}
      # shellcheck disable=SC2034  # used in serve.sh
      REASON=stale
      ;;
    $'not-ready\n'*) PROBLEM=${VALUE#*$'\n'} ;;
  esac
  VALUE=
  return "$rc"
}

# <step as JSON>: what the review says about the changes -> FACTS, or PROBLEM.
bw_edit_prepare() {
  bw_edit_read review "$1" || return 1
  [[ $VALUE ]] || return 1
  FACTS+=$VALUE$'\n'
}

# <step as JSON>. Whatever fails before `bw edit` leaves the entry as it was.
bw_edit() {
  local command rc=0
  # shellcheck disable=SC2034  # used in serve.sh
  REFRESH=1
  bw_run sync >/dev/null || rc=$?
  if [[ $rc != 0 ]]; then
    step_failed 'bw sync' "$rc"
    return 1
  fi
  bw_edit_read write "$1" || rc=$?
  if [[ $rc != 0 ]]; then
    unset VALUE
    step_failed "$VALUE_COMMAND" "$rc"
    return 1
  fi
  [[ $VALUE ]] || target_failed "$VALUE_COMMAND" 0 "$PROBLEM" || return 1
  command="bw edit item ${VALUE_COMMAND##* }"
  audit writing "$1" || target_failed "$command" 1 'the audit log cannot be written' || return 1
  (
    trap '' HUP INT QUIT TERM
    # `bw` can stop before it has read all.
    { printf %s "$VALUE" 2>/dev/null || :; } | bw_run edit item "${command##* }" >/dev/null
  ) || rc=$?
  unset VALUE
  [[ $rc == 0 ]] || {
    step_failed "$command" "$rc"
    return 1
  }
}
