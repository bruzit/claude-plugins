# shellcheck shell=bash
# shellcheck disable=SC2016  # jq filters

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
