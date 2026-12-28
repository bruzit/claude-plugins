# shellcheck shell=bash

REF=00000000-0000-4000-8000-000000000001
PLAN=$BATS_TEST_TMPDIR/plan.yaml

submit_file() {
  run_logged countersign submit "$PLAN"
  assert_success
  # shellcheck disable=SC2154  # set by run
  id=${lines[0]}
  # shellcheck disable=SC2034  # used in the tests
  file=$COUNTERSIGN_STATE_DIR/spool/state/$id.json
  # shellcheck disable=SC2034
  pending=$COUNTERSIGN_STATE_DIR/spool/pending/$id.yaml
}

# <field…>: one step per field of the entry REF.
submit_plan() {
  local field n=0
  printf 'version: 1\ntitle: Nothing\nreason: you asked for it\nsteps:\n' >"$PLAN"
  for field; do
    printf '  - {id: s%s, op: bw-show, from: %s}\n' "$((n++))" "'bw:$REF#${field//\'/}'" >>"$PLAN"
  done
  submit_file
}

# Approves the plan in the terminal and hides its [<n>] values.
approve() {
  local n shown
  wait_for_tty 'Apply?'
  shown=$(grep -aoF 'any key hides it' "$COUNTERSIGN_TTY_OUT" | wc -l)
  tty_feed y
  for ((n = 1; n <= ${1:-1}; n++)); do
    wait_for_tty 'any key hides it' "$((shown + n))"
    sleep 0.2
    tty_feed ''
  done
}

wait_for_state() {
  local _
  for _ in {1..100}; do
    [[ $(jq -r .state "$file") != "$1" ]] || return 0
    sleep 0.1
  done
  fail "state is not $1: $(<"$file")"
}

assert_state() {
  run jq -r .state "$file"
  assert_output "$1"
}

# Ends the input of a running `serve`; start_serve opened the pipe for reading too.
close_feed() {
  exec {FEED}>&-
  unset FEED
}

# The value is in the terminal, as it is, and in no other place.
assert_only_in_terminal() {
  [[ $(tty_out; printf x) == *"$1"* ]] || fail "not in the terminal: $1"
  mv "$COUNTERSIGN_TTY_OUT" "$COUNTERSIGN_TTY_OUT.shown"
  : >"$COUNTERSIGN_TTY_OUT"
  assert_no_canary
}
