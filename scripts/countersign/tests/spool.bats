#!/usr/bin/env bats
# shellcheck disable=SC2016  # texts and code of inner shells
# shellcheck disable=SC2154  # set by submit_file
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers
load review

edit_state() {
  jq "$1" "$file" >"$BATS_TEST_TMPDIR/state.json"
  mv "$BATS_TEST_TMPDIR/state.json" "$file"
}

assert_reason() {
  run_logged countersign status "$id"
  assert_failure 12
  assert_output --partial "\"reason\":\"$1\""
  assert [ ! -e "$pending" ]
}

# `serve` still takes and shows a plan.
assert_alive() {
  : >"$COUNTERSIGN_TTY_OUT"
  submit_plan password
  wait_for_tty 'Apply?'
  wait_for_tty "Plan $id  sha256"
  assert_no_canary
}

@test "new plan appears within about 2 s" {
  start_unlocked
  : >"$COUNTERSIGN_TTY_OUT"
  submit_plan password
  local start=${EPOCHREALTIME/./}
  wait_for_tty '$ bw sync'
  assert [ "$((${EPOCHREALTIME/./} - start))" -lt 3500000 ]
  assert_no_canary
}

@test "two plans come one after the other, the older first" {
  local first
  submit_plan password
  first=$id
  submit_plan notes
  touch -d '1 minute ago' "$pending"
  start_unlocked
  wait_for_tty 'Shows you the note'
  run tty_out
  refute_output --partial "Plan $first"
  approve
  wait_for_state 'done'
  wait_for_tty 'Shows you the password'
  wait_for_tty 'Apply?' 2
  tty_feed y
  wait_for_tty CANARY-password-1
  assert_only_in_terminal CANARY-notes-1
}

@test "a line typed in parts is read as one" {
  start_unlocked
  printf q >&"$FEED"
  sleep 2.5
  printf 'x\n' >&"$FEED"
  sleep 0.5
  kill -0 "$SERVE"
  printf x >&"$FEED"
  sleep 2.5
  printf 'q\n' >&"$FEED"
  sleep 0.5
  kill -0 "$SERVE"
  tty_feed q
  wait "$SERVE"
  run vault_status
  assert_output locked
  assert_no_canary
}

@test "changed pending file is refused" {
  submit_plan password
  sed -i 's/Nothing/Other/' "$pending"
  start_unlocked
  wait_for_state closed
  assert_reason invalid
  run tty_out
  refute_output --partial 'Apply?'
  assert_alive
  assert_no_canary
}

@test "plan that breaks the rules is refused although its hash is right" {
  local text
  start_unlocked
  for text in 'foo' 'a: [' "$(sed 's/bw-show/bw-edit/' "$PLAN" 2>/dev/null)x"; do
    # `serve` must not see the plan before it is replaced.
    kill -STOP "$SERVE"
    submit_plan password
    printf '%s\n' "$text" >"$pending"
    edit_state ".sha256 = \"$(sha256sum <"$pending" | head -c 64)\" | .state = \"pending\" | .reason = null"
    kill -CONT "$SERVE"
    wait_for_state closed
    assert_reason invalid
  done
  assert_alive
  assert_no_canary
}

@test "names, links and other things in the spool do not stop serve" {
  local name dir=$COUNTERSIGN_STATE_DIR/spool/pending
  submit_plan password
  cp "$pending" "$BATS_TEST_TMPDIR/copy"
  rm "$pending"
  ln -s "$BATS_TEST_TMPDIR/copy" "$pending"
  for name in 0000000g.yaml 00000001 00000001.yml .yaml 'a b.yaml' $'x\n00000001.yaml' '$(touch x).yaml' '*'; do
    touch "$dir/$name"
  done
  mkdir "$dir/00000002.yaml" "$dir/00000002.yaml/a"
  mkfifo "$dir/00000003.yaml"
  ln -s /dev/zero "$dir/00000004.yaml"
  ln -s missing "$dir/00000005.yaml"
  head -c 70000 /dev/zero >"$dir/00000006.yaml"
  touch "$dir/0000000"{7,8,9,a}.yaml
  mkfifo "${dir%/*}/state/00000007.json"
  echo '[1' >"${dir%/*}/state/00000008.json"
  echo '{"state":"pending"}' >"${dir%/*}/state/00000009.json"
  ln -s /dev/zero "${dir%/*}/state/0000000a.json"
  start_unlocked
  wait_for_state closed
  assert_reason invalid
  assert [ -e "$BATS_TEST_TMPDIR/copy" ]
  assert_alive
  run bash -c 'cd "$1" && ls 0000000[2-9a].yaml ../state/0000000[7-9a].json' _ "$dir"
  refute_output --regexp '^0'
  refute_output --regexp $'\n(0|\\.\\./state)'
  assert_no_canary
}

@test "vanished plan and vanished state do not stop serve" {
  start_unlocked
  kill -STOP "$SERVE"
  submit_plan password
  rm "$pending"
  submit_plan password
  rm "$file"
  kill -CONT "$SERVE"
  assert_alive
  rm "$file"
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_tty 'any key hides it'
  tty_feed ''
  assert_alive
  assert_no_canary
}

@test "deleted spool does not cost a later plan" {
  start_unlocked
  rm -r "$COUNTERSIGN_STATE_DIR/spool"
  submit_plan password
  wait_for_tty 'Apply?'
  tty_feed q
  wait_for_tty 'stays waiting'
  assert_state pending
  assert_no_canary
}

@test "spool that cannot be written leaves the plan waiting" {
  start_unlocked
  rm -r "$COUNTERSIGN_STATE_DIR/spool/work"
  touch "$COUNTERSIGN_STATE_DIR/spool/work"
  submit_plan password
  wait_for_tty 'The spool cannot be written.'
  assert_state pending
  rm "$COUNTERSIGN_STATE_DIR/spool/work"
  tty_feed l
  wait_for_tty 'Apply?'
  assert_no_canary
}

@test "plan is decided once: a pending file put back is dropped" {
  submit_plan password
  cp "$pending" "$BATS_TEST_TMPDIR/copy"
  start_unlocked
  approve
  wait_for_state 'done'
  wait_for_tty 'done.'
  mv "$BATS_TEST_TMPDIR/copy" "$pending"
  tty_feed l
  assert_only_in_terminal CANARY-password-1
  sleep 3
  assert [ ! -e "$pending" ]
  assert_state 'done'
  run grep -c 'event":"approved' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output 1
}

@test "plan over 24 h old is closed, also when it gets old at the prompt" {
  submit_plan password
  edit_state '.submitted = (now - 86500 | floor | todate)'
  start_unlocked
  wait_for_state closed
  assert_reason expired
  run jq -r .reason "$file"
  assert_output expired
  kill -STOP "$SERVE"
  submit_plan password
  edit_state '.submitted = (now - 86390 | floor | todate)'
  kill -CONT "$SERVE"
  wait_for_tty 'Apply?'
  sleep 11
  tty_feed y
  wait_for_state closed
  assert_reason expired
  assert_no_canary
}

@test "interrupted plan is closed at start" {
  submit_plan password notes
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_tty 'any key hides it'
  tty_feed ''
  wait_for_tty 'any key hides it' 2
  kill -KILL "$SERVE"
  wait "$SERVE" || :
  assert_state applying
  exec {FEED}>&-
  COUNTERSIGN_TTY_IN=/dev/null COUNTERSIGN_TTY_OUT=/dev/null run_logged countersign serve
  run_logged countersign status "$id"
  assert_failure 12
  run jq -c '[.reason, .steps[].state, .finished != null]' <<<"$output"
  assert_output '["interrupted","done","pending",true]'
  run jq -r .event "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_line --index 7 closed
  assert_only_in_terminal CANARY-password-1
}

@test "start tidies the spool" {
  local spool=$COUNTERSIGN_STATE_DIR/spool old
  submit_plan password
  old=$file
  touch -d '8 days ago' "$file" "$pending"
  submit_plan password
  touch -d '6 days ago' "$file"
  edit_state '.submitted = (now - 6 * 86400 | floor | todate) | .state = "done"'
  touch -d '6 days ago' "$file"
  mkdir "$spool/submit.old" "$spool/submit.new" "$spool/work"
  touch "$spool/submit.old/plan" "$spool/work/plan"
  touch -d '2 hours ago' "$spool/submit.old"
  COUNTERSIGN_TTY_IN=/dev/null run_logged countersign serve
  assert [ ! -e "$old" ]
  assert [ -e "$file" ]
  run bash -c 'cd "$1" && find . -mindepth 1 ! -path "./state/*" | sort' _ "$spool"
  assert_output $'./pending\n./pending/'"$id"$'.yaml\n./state\n./submit.new\n./work\n./work/err\n./work/state'
  assert_no_canary
}

@test "state without a plan is closed at start, but not that of a running submit" {
  submit_plan password
  rm "$pending"
  COUNTERSIGN_TTY_IN=/dev/null run_logged countersign serve
  assert_state pending
  edit_state '.submitted = (now - 90 | floor | todate)'
  COUNTERSIGN_TTY_IN=/dev/null run_logged countersign serve
  assert_reason invalid
  assert_no_canary
}

@test "serve needs yq 4" {
  rm "$BIN/yq"
  tty_feed CANARY-PASSWORD q
  run_logged countersign serve
  assert_failure 1
  assert_output --partial 'needs yq 4'
  run grep '^bw' "$FAKE_LOG"
  assert_output ''
  assert_no_canary
}
