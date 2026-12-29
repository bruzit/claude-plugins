#!/usr/bin/env bats

load helpers
load review

@test "on a real terminal: held key, echo and resize" {
  type -P python3 >/dev/null || skip 'needs python3'
  submit_plan password
  unset COUNTERSIGN_TTY_IN COUNTERSIGN_TTY_OUT
  PATH=$BIN run /usr/bin/python3 "$BATS_TEST_DIRNAME/terminal.py" "$BASH" "$ROOT/countersign" serve
  assert_success
  assert_output ''
  # shellcheck disable=SC2154  # set by submit_file
  run jq -r .state "$file"
  assert_output 'done'
  COUNTERSIGN_TTY_OUT=$OUT assert_no_canary
}
