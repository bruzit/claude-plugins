#!/usr/bin/env bats
# shellcheck disable=SC2016  # texts and code of inner shells
# shellcheck disable=SC2154  # set by submit_file
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers
load review

@test "audit has every event and no value" {
  start_unlocked
  submit_plan password
  approve
  wait_for_state 'done'
  submit_plan notes
  wait_for_tty 'Apply?' 2
  tty_feed r
  wait_for_tty 'Comment for'
  tty_feed foo
  wait_for_state closed
  edit_db '.items[0].login.password = null'
  submit_plan password
  wait_for_state closed
  submit_plan totp
  wait_for_tty 'Apply?' 3
  edit_db '.items[0].login.totp = null'
  tty_feed y
  wait_for_state failed
  tty_feed q
  wait "$SERVE"
  run jq -r .event "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output "$(printf '%s\n' start unlock opened approved revealed 'done' opened rejected closed opened approved failed lock)"
  run jq -c 'select(.event == "revealed" or .event == "failed" or .event == "closed")
    | [.plan != null, (.sha256 | length), .step, .op, .refs, .reason, .result]' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output - <<EOF
[true,64,"s0","bw-show",["bw:$REF#password"],null,"done"]
[true,64,null,null,null,"stale",null]
[true,64,"s0","bw-show",["bw:$REF#totp"],null,"failed"]
EOF
  run jq -s 'map(.seq) == [range(1; length + 1)]' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output true
  run cmp "$COUNTERSIGN_STATE_DIR/audit.jsonl" "$FAKE_JOURNAL"
  assert_success
  run grep -c '^logger -t countersign$' "$FAKE_LOG"
  assert_output 13
  run grep -cE 'Nothing|you asked|foo' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output 0
  run stat -c %a "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output 600
  assert_only_in_terminal CANARY-password-1
}

@test "audit counts on after a restart, also behind a broken line" {
  mkdir -p "$COUNTERSIGN_STATE_DIR"
  printf '{"seq":41}\n{"seq":"x"}\nfoo\n' >"$COUNTERSIGN_STATE_DIR/audit.jsonl"
  start_unlocked
  run jq -Rc 'fromjson? | [.seq, .event]' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output $'[41,null]\n["x",null]\n[42,"start"]\n[43,"unlock"]'
  assert_no_canary
}

@test "without an audit record nothing is shown" {
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  rm "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  mkdir "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  tty_feed y
  wait_for_tty 'Not run'
  assert_state pending
  assert_no_canary
}
