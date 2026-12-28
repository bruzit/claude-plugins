# shellcheck shell=bash

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  local cmd
  ROOT=${BATS_TEST_DIRNAME%/*}
  # The only PATH of the code under test: without the fake there is no `bw`, never the real one.
  BIN=$BATS_TEST_TMPDIR/bin
  OUT=$BATS_TEST_TMPDIR/out
  export HOME=$BATS_TEST_TMPDIR/home TMPDIR=$BATS_TEST_TMPDIR/tmp
  export COUNTERSIGN_STATE_DIR=$BATS_TEST_TMPDIR/state
  export COUNTERSIGN_TTY_IN=$BATS_TEST_TMPDIR/tty_in COUNTERSIGN_TTY_OUT=$BATS_TEST_TMPDIR/tty_out
  export FAKE_BW=$BATS_TEST_DIRNAME/bin/bw FAKE_BW_DB=$BATS_TEST_TMPDIR/db.json FAKE_LOG=$BATS_TEST_TMPDIR/log
  mkdir "$BIN" "$HOME" "$TMPDIR" "$COUNTERSIGN_STATE_DIR"
  touch "$OUT" "$FAKE_LOG" "$COUNTERSIGN_TTY_IN" "$COUNTERSIGN_TTY_OUT"
  for cmd in bw chmod flock jq mkdir readlink setsid; do
    ln -s "$BATS_TEST_DIRNAME/bin/shim" "$BIN/$cmd"
  done
  seed_db
}

teardown() {
  [[ ! ${SERVE:-} ]] || kill -KILL "$SERVE" 2>/dev/null || :
}

seed_db() {
  jq -n '
    def id($n): "00000000-0000-4000-8000-00000000000\($n)";
    def login($n): {username: "alice", password: "CANARY-password-\($n)", totp: "CANARY-totp-\($n)",
      uris: [{uri: "https://example.com"}]};
    {
      status: "locked",
      folders: [{id: id("a"), name: "Infra"}, {id: id("b"), name: "Infra/NAS"}, {id: id("c"), name: "Home"}],
      items: [
        {id: id(1), type: 1, folderId: id("a"), name: "NAS admin", notes: "CANARY-notes-1\nsecond line", login: login(1),
          passwordHistory: [{lastUsedDate: "2026-01-01T00:00:00.000Z", password: "CANARY-history-1"}],
          fields: [{type: 0, name: "port", value: "443"}, {type: 1, name: "pin", value: "CANARY-field-1"}]},
        {id: id(2), type: 1, folderId: id("b"), name: "esc\u001b[31mred", notes: null, login: login(2),
          newSecretThing: "CANARY-UNKNOWN-1", fields: [{type: 9, name: "new", value: "CANARY-field-2"}]},
        {id: id(3), type: 1, folderId: id("c"), name: "Router", notes: null, login: login(3)},
        {id: id(4), type: 2, folderId: id("c"), name: "Note", notes: "CANARY-notes-4\nsecond line", secureNote: {type: 0}},
        {id: id(5), type: 3, folderId: null, name: "Card", notes: "CANARY-notes-5\nsecond line",
          card: {number: "CANARY-number-5", code: "CANARY-code-5"}},
        {id: id(6), type: 1, folderId: id("a"), name: "Old", notes: null, login: login(6),
          deletedDate: "2026-01-01T00:00:00.000Z"}
      ]
    }' >"$FAKE_BW_DB"
}

countersign() {
  PATH=$BIN "$BASH" "$ROOT/countersign" "$@"
}

run_logged() {
  run "$@"
  # shellcheck disable=SC2154  # set by run
  printf '%s\n' "$output" >>"$OUT"
}

# Runs `serve` in the background with a terminal that stays open: SERVE is its process ID.
start_serve() {
  rm "$COUNTERSIGN_TTY_IN"
  mkfifo "$COUNTERSIGN_TTY_IN"
  exec {FEED}<>"$COUNTERSIGN_TTY_IN"
  # Without job control a background command starts with INT and QUIT ignored, which no trap can undo.
  PATH=$BIN /usr/bin/env --default-signal=INT,QUIT \
    "$BASH" "$ROOT/countersign" serve >>"$OUT" 2>&1 3>&- {FEED}>&- &
  SERVE=$!
}

tty_feed() {
  if [[ ${FEED:-} ]]; then
    printf '%s\n' "$@" >&"$FEED"
  else
    printf '%s\n' "$@" >"$COUNTERSIGN_TTY_IN"
  fi
}

tty_out() {
  cat "$COUNTERSIGN_TTY_OUT"
}

wait_for_tty() {
  local _
  for _ in {1..100}; do
    ! grep -qF -- "$1" "$COUNTERSIGN_TTY_OUT" || return 0
    sleep 0.1
  done
  fail "not in the terminal: $1"
}

vault_status() {
  jq -r .status "$FAKE_BW_DB"
}

assert_no_canary() {
  run grep -rlE 'CANARY|Q0FOQVJZ|NBTkFSW|DQU5BUl' \
    "$COUNTERSIGN_STATE_DIR" "$TMPDIR" "$FAKE_LOG" "$OUT" "$COUNTERSIGN_TTY_OUT"
  assert_failure 1
}
