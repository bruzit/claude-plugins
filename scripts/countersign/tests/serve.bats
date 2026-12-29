#!/usr/bin/env bats
# shellcheck disable=SC2016  # expanded by the inner shell
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers

assert_locked() {
  run vault_status
  assert_output locked
  run grep -c '^bw --nointeraction lock$' "$FAKE_LOG"
  assert_output 1
}

@test "unlocks and locks on q" {
  tty_feed CANARY-PASSWORD other q
  run_logged countersign serve
  assert_success
  assert_output ''
  run tty_out
  assert_line 'Unlocked. q lock and quit, l show waiting plans again'
  assert_line '  out    Your vault is locked.'
  assert_locked
  # Without setsid a second Ctrl-C kills the real `bw lock`; the fake, a Bash script, would survive it.
  run cat "$FAKE_LOG"
  assert_line 'setsid --wait timeout -k 5 60 bw --nointeraction lock'
  run stat -c %a "$COUNTERSIGN_STATE_DIR" "$COUNTERSIGN_STATE_DIR/bw" "$COUNTERSIGN_STATE_DIR/serve.lock"
  assert_output $'700\n700\n600'
  assert_no_canary
}

@test "logs in when unauthenticated" {
  jq '.status = "unauthenticated"' "$FAKE_BW_DB" >"$BATS_TEST_TMPDIR/db" && mv "$BATS_TEST_TMPDIR/db" "$FAKE_BW_DB"
  tty_feed alice@example.com CANARY-PASSWORD q
  run_logged countersign serve
  assert_success
  run cat "$FAKE_LOG"
  assert_line 'bw login --raw'
  refute_line 'bw unlock --raw'
  assert_locked
  assert_no_canary
}

@test "wrong password exits 1" {
  tty_feed wrong q
  run_logged countersign serve
  assert_failure 1
  assert_output 'countersign: Bitwarden is not unlocked'
  run tty_out
  assert_output --partial 'Invalid master password.'
  refute_output --partial '‹secret output›'
  refute_output --partial Unlocked
  assert_no_canary
}

@test "unlock without a session key exits 1 and locks" {
  tty_feed CANARY-SILENT q
  run_logged countersign serve
  assert_failure 1
  assert_locked
  assert_no_canary
}

@test "failed status exits 1 without a password prompt" {
  export FAKE_BW_FAIL=status
  run_logged countersign serve
  assert_failure 1
  run cat "$FAKE_LOG"
  refute_output --partial unlock
}

@test "end of input locks" {
  tty_feed CANARY-PASSWORD
  run_logged countersign serve
  assert_success
  assert_locked
  assert_no_canary
}

@test "signals lock" {
  local signal rc
  for signal in HUP:129 INT:130 QUIT:131 TERM:143; do
    : >"$COUNTERSIGN_TTY_OUT"
    : >"$FAKE_LOG"
    start_serve
    tty_feed CANARY-PASSWORD
    wait_for_tty Unlocked
    kill -s "${signal%:*}" "$SERVE"
    rc=0
    wait "$SERVE" || rc=$?
    assert_equal "$rc" "${signal#*:}"
    assert_locked
    assert_no_canary
  done
}

@test "signal in the idle loop does not crash a slow lock" {
  local rc=0
  shorten_timeout
  export FAKE_BW_HANG=lock
  start_unlocked
  sleep 0.5
  kill -TERM "$SERVE"
  wait "$SERVE" || rc=$?
  # Not 139, a segmentation fault: the lock itself failed.
  assert_equal "$rc" 1
  run jq -r .event "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_line lock
  assert_no_canary
}

@test "signal during the password prompt locks" {
  local rc=0
  start_serve
  wait_for_tty 'Master password'
  kill -TERM "$SERVE"
  tty_feed CANARY-PASSWORD
  wait "$SERVE" || rc=$?
  assert_equal "$rc" 143
  assert_locked
  assert_no_canary
}

@test "failed lock is reported" {
  export FAKE_BW_FAIL=lock
  tty_feed CANARY-PASSWORD q
  run_logged countersign serve
  assert_failure 1
  run tty_out
  assert_output --partial 'bw lock failed'
  assert_no_canary
}

@test "second serve is refused" {
  start_serve
  tty_feed CANARY-PASSWORD
  wait_for_tty Unlocked
  COUNTERSIGN_TTY_OUT=/dev/null run_logged countersign serve
  assert_failure 1
  assert_output 'countersign: already running'
  tty_feed q
  wait "$SERVE"
  assert_locked
}

@test "serve starts although a check holds the lock for a moment" {
  /usr/bin/flock -s "$COUNTERSIGN_STATE_DIR/serve.lock" /usr/bin/sleep 0.5 &
  sleep 0.2
  tty_feed CANARY-PASSWORD q
  run_logged countersign serve
  assert_success
  assert_no_canary
}

@test "refuses to run from the marketplace clone" {
  mkdir -p "$HOME/.claude/plugins/marketplaces"
  cp -r "$ROOT" "$HOME/.claude/plugins/marketplaces/countersign"
  ln -s "$HOME/.claude/plugins/marketplaces/countersign/countersign" "$HOME/link"
  ROOT=$HOME/.claude/plugins/marketplaces/countersign run_logged countersign serve
  assert_failure 1
  assert_output --partial 'not from ~/.claude/plugins'
  PATH=$BIN run_logged "$BASH" "$HOME/link" serve
  assert_failure 1
  assert_output --partial 'not from ~/.claude/plugins'
  run grep '^bw' "$FAKE_LOG"
  assert_output ''
}

@test "refuses xtrace" {
  PATH=$BIN run_logged "$BASH" -x "$ROOT/countersign" serve
  assert_failure 1
  assert_output --partial 'countersign: refuses to run with xtrace'
  run cat "$FAKE_LOG"
  assert_output ''
}

@test "without a terminal exits 1" {
  COUNTERSIGN_TTY_IN=$BATS_TEST_TMPDIR/missing run_logged countersign serve
  assert_failure 1
  assert_output 'countersign: no terminal'
}

@test "session key is no argument and in no output" {
  # Exported by the caller, the script's own variables would reach every child.
  export SESSION=foo line=foo
  tty_feed CANARY-PASSWORD q
  PATH=$BIN run_logged "$BASH" -a "$ROOT/countersign" serve
  assert_success
  assert_locked
  assert_no_canary
}

@test "BW_SESSION of the caller is not passed on" {
  export BW_SESSION=CANARY-CALLER BW_CLEANEXIT=CANARY-CALLER BITWARDENCLI_DEBUG=CANARY-CALLER
  tty_feed CANARY-PASSWORD q
  run_logged countersign serve
  assert_success
  assert_no_canary
}

@test "command, stderr and exit code are shown" {
  export FAKE_BW_FAIL=lock
  tty_feed CANARY-PASSWORD q
  run_logged countersign serve
  run tty_out
  assert_line '$ bw status'
  assert_line '$ bw unlock --raw'
  assert_line '  out    ‹secret output›'
  assert_line '  exit   0'
  assert_line '$ bw lock'
  assert_line '  err    Fake failure of lock, session ‹session key›?[31m.'
  assert_line '  exit   1'
}

@test "bw_run passes stdout on and hides it in the terminal" {
  jq '.status = "unlocked"' "$FAKE_BW_DB" >"$BATS_TEST_TMPDIR/db" && mv "$BATS_TEST_TMPDIR/db" "$FAKE_BW_DB"
  PATH=$BIN run "$BASH" -c 'set -euo pipefail
    . "$1/lib/common.sh"; . "$1/lib/bw.sh"
    STATE=$COUNTERSIGN_STATE_DIR SESSION=CANARY-SESSION
    exec {TTY_OUT}>"$COUNTERSIGN_TTY_OUT"
    bw_run list items
    bw_run get item missing || exit "$?"' _ "$ROOT"
  assert_failure 1
  assert_output --partial CANARY-password-1
  run tty_out
  assert_output - <<'EOF'
$ bw list items
  out    ‹secret output›
  exit   0
$ bw get item missing
  err    Not found.
  exit   1
EOF
  assert_no_canary
}

@test "sanitize replaces control characters and direction overrides" {
  run "$BASH" -c '. "$1/lib/common.sh"; sanitize' _ "$ROOT" <<<$'a\e[31mb\xc2\x9bc\xe2\x80\xaed\xe2\x81\xa6e'
  assert_output 'a?[31mb?c?d?e'
}

@test "harness catches a planted canary" {
  local file text
  assert_no_canary
  for file in "$COUNTERSIGN_STATE_DIR/x" "$HOME/x" "$TMPDIR/x" "$FAKE_LOG" "$FAKE_JOURNAL" "$OUT" "$COUNTERSIGN_TTY_OUT"; do
    for text in CANARY-1 "$(printf CANARY-1 | base64)" "$(printf xCANARY-1 | base64)" "$(printf xxCANARY-1 | base64)"; do
      printf '%s\n' "$text" >"$file"
      run assert_no_canary
      assert_failure
      : >"$file"
    done
  done
}

@test "harness logs an exported canary" {
  foo=CANARY-1 "$BIN/jq" -n 1
  run assert_no_canary
  assert_failure
}
