# shellcheck shell=bash
# shellcheck disable=SC2016  # jq filters

# Plan on stdin -> JSON, per step the entry it changes or the secret it shows or writes; for `env-write` what each key gets.
# Fails when an entry is gone or a field not set.
plan_targets() {
  jq -c --slurpfile snapshot "$STATE/snapshot.json" "$CLEAN"'
    def short: clean | if length > 80 then .[:60] + "…" + .[-19:] else . end;
    def entry($id): first($snapshot[0].items[] | select(.id == $id)) // error("gone");
    def place: "Bitwarden \([.folder, .name] | map(values | short) | join("/") | tojson)";
    def target: capture("\\Abw:(?<id>[^#]+)#(?<field>.+)\\z") as $ref
    | entry($ref.id)
    | (if $ref.field | startswith("field:") then
        ([.fields[]? | select(.name == $ref.field[6:] and (.set or (.value // "") != ""))] | length) as $count
        | if $count == 0 then error("not set") else "field \($ref.field[6:] | short | tojson)" end
        + if $count > 1 then " (the first of \($count))" else "" end
      elif .[$ref.field].set then {password: "password", totp: "current TOTP code", notes: "note"}[$ref.field]
      else error("not set") end) as $what
    | "the \($what) of \(place)";
    .steps | map(if .from then .from | target
      elif .target then entry(.target[3:]) | place
      else .values | map_values(if .from then .from | target else "the text \(.literal | tojson), from the session" end) end)
  ' 2>/dev/null
}

# <plan> <columns> <targets>: with FACTS, the text to decide on. Every line is cut to the width of the terminal here,
# so that text of the plan or the vault never starts a line.
review_text() {
  printf '%s\n' "$RECORD" "$1" "$3" "$FACTS" | jq -r --arg columns "$2" --arg home "$HOME" "$CLEAN"'
    def wrap($first; $next):
      reduce explode[] as $c ({lines: [], line: $first, width: ($first | length)};
        (if $c >= 4352 then 2 else 1 end) as $w
        | if .width + $w >= ($columns | tonumber) then .lines += [.line] | .line = $next | .width = ($next | length) else . end
        | .line += ([$c] | implode) | .width += $w)
      | (.lines + [.line])[];
    . as $record | input as $plan | input as $targets | [inputs] as $facts
    | ($record.claimed.cwd | tostring | if startswith($home + "/") then "~" + .[($home | length):] else . end
        | clean | .[:200] | tojson | "pid \($record.claimed.pid | tostring | clean | .[:10]) · \(.)"
        | wrap("Plan \($record.id)  sha256 \($record.sha256[:12])  claimed: "; "  claimed: ")),
      ($plan.title | tojson | wrap("claimed title: "; "  claimed title: ")),
      ($plan.reason // empty | tojson | wrap("claimed reason: "; "  claimed reason: ")),
      ($plan.steps | to_entries[] | $targets[.key] as $target | $facts[.key] as $facts | .value
        | if .op == "bw-show" then "Shows you \($target)." | wrap(""; "    ")
          elif .op == "bw-edit" then ("Changes \($target):" | wrap(""; "    ")), ($facts[] | wrap("  "; "    "))
          elif .op == "file-write" then
            ("Writes all of \($target) to \(.path | tojson)"
              + if $facts.new then ", a new file." else " and replaces the whole file, now \($facts.size) bytes." end | wrap(""; "    ")),
            (select($facts.new | not) | "What the file holds now is lost for good." | wrap(""; "    "))
          else
            (.values | length - ($facts.replaced | length)) as $added
            | ("Writes \(.path | tojson)" + if $facts.new then ", a new file:" else
                ": lines replaced \($facts.replaced | length), added \($added), kept \($facts.kept)" end | wrap(""; "    ")),
              ($target | to_entries[] | "\(.key)\(if .key | IN($facts.replaced[]) then " (replaced)" else "" end): \(.value)"
                | wrap("  "; "      ")),
              (select($facts.replaced != []) | "What the replaced lines hold now is lost for good." | wrap(""; "    "))
          end),
      (select(any($plan.steps[]; .path))
        | "The agent learns only \(if any($plan.steps[]; .values) then "path and names" else "the path" end), but all that runs as you can read a file." | wrap(""; "    ")),
      ($plan.steps | map(select(.op == "bw-show")) | length | if . == 0 then empty elif . == 1 then "The agent does not get it."
        else "These are \(.) secrets, shown one after the other. The agent does not get them." end | wrap(""; "    ")),
      # Last, as a long plan scrolls out of the window.
      (select(any($plan.steps[]; .op == "bw-edit"))
        | "Warnings of all steps:",
          ($facts[] | arrays[] | select(startswith("! ")) | wrap("  "; "    ")),
          ("! \"Autofill on page load\", if set in a changed login, falls back to your default" | wrap("  "; "    "))),
      ([$plan.steps | to_entries[] | $targets[.key] as $target | .value.uris // {} | (.replace // {})[], .add[]?
          | "\(tojson) in \($target)"]
        | select(. != []) | "New URLs, where Bitwarden fills in the password:", (.[] | wrap("  "; "    ")))
  '
}
