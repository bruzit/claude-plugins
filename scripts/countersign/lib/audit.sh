# shellcheck shell=bash

audit_start() {
  touch "$STATE/audit.jsonl"
  # A power cut can leave a broken line, also without its end.
  [[ ! $(tail -c 1 "$STATE/audit.jsonl") ]] || echo >>"$STATE/audit.jsonl"
  SEQ=$(jq -Rn 'reduce (inputs | fromjson? | .seq? | numbers) as $n (0; [., $n] | max)' "$STATE/audit.jsonl") &&
    audit start
}

# <event> [<step of the plan as JSON> <result>]: one line about RECORD.
# Never a value, literal, title, reason text or comment.
audit() {
  local line
  if ! line=$(printf '%s\n' "${RECORD:-null}" "${2:-null}" |
    jq -c --arg event "$1" --arg result "${3-}" --argjson seq "$((SEQ + 1))" '. as $plan | input as $step
      | {seq: $seq, ts: (now | floor | todate), event: $event, actor: (if $event == "opened" then "agent" else "human" end)}
      + if $plan then $plan | {plan: .id, sha256} else {} end
      + if $event == "opened" then $plan | {submitted, claimed} elif $event == "closed" then $plan | {reason} else {} end
      + if $step then $step | {step: .id, op, refs: [.from, .target, .values[]?.from | values]} + if .path then {path} else {} end else {} end
      + if $result != "" then {$result} else {} end') ||
    ! { printf '%s\n' "$line" >>"$STATE/audit.jsonl"; } 2>/dev/null; then
    say 'The audit log cannot be written.'
    return 1
  fi
  SEQ=$((SEQ + 1))
  printf '%s\n' "$line" | timeout 5 logger -t countersign || say 'The system journal cannot be written.'
}
