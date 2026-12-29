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
  export COUNTERSIGN_STATE_DIR=$BATS_TEST_TMPDIR/state COUNTERSIGN_CONFIG_DIR=$BATS_TEST_TMPDIR/config
  export COUNTERSIGN_TTY_IN=$BATS_TEST_TMPDIR/tty_in COUNTERSIGN_TTY_OUT=$BATS_TEST_TMPDIR/tty_out
  export FAKE_BW=$BATS_TEST_DIRNAME/bin/bw FAKE_BW_DB=$BATS_TEST_TMPDIR/db.json FAKE_LOG=$BATS_TEST_TMPDIR/log
  export FAKE_JOURNAL=$BATS_TEST_TMPDIR/journal
  mkdir "$BIN" "$HOME" "$TMPDIR" "$COUNTERSIGN_STATE_DIR" "$COUNTERSIGN_CONFIG_DIR"
  touch "$OUT" "$FAKE_LOG" "$FAKE_JOURNAL" "$COUNTERSIGN_TTY_IN" "$COUNTERSIGN_TTY_OUT"
  for cmd in bw chmod find flock git head jq ln logger mkdir mktemp mv readlink rm setsid sha256sum sleep stat stty tail tee timeout touch yq; do
    ln -s "$BATS_TEST_DIRNAME/bin/shim" "$BIN/$cmd"
  done
  seed_db
}

teardown() {
  if [[ ${SERVE:-} ]]; then
    kill -KILL -- "-$SERVE" || :
    wait "$SERVE" || :
  fi 2>/dev/null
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
          revisionDate: "2026-01-02T00:00:00.000Z",
          fields: [{type: 0, name: "port", value: "443"}, {type: 1, name: "pin", value: "CANARY-field-1"},
            {type: 2, name: "shared", value: "true"}, {type: 3, name: "link", value: null, linkedId: 101}]},
        {id: id(2), type: 1, folderId: id("b"), name: "esc\u001b[31mred", notes: null, login: login(2),
          newSecretThing: "CANARY-UNKNOWN-1", fields: [{type: 9, name: "new", value: "CANARY-field-2"}]},
        {id: id(3), type: 1, folderId: id("c"), name: "Router", notes: null,
          login: {username: null, password: null, totp: "", uris: null, fido2Credentials: [{userHandle: "CANARY-passkey-3"}]}},
        {id: id(4), type: 2, folderId: id("c"), name: "Note", notes: "CANARY-notes-4\nsecond line", secureNote: {type: 0},
          fields: [{type: 1, name: "empty", value: ""}]},
        {id: id(5), type: 3, folderId: null, name: "Card", notes: "CANARY-notes-5\nsecond line",
          card: {number: "CANARY-number-5", code: "CANARY-code-5"}},
        {id: id(6), type: 1, folderId: id("a"), name: "Old", notes: null, login: login(6),
          deletedDate: "2026-01-01T00:00:00.000Z"},
        {id: id(7), type: 4, folderId: id("b"), name: "Identity", notes: "CANARY-notes-7",
          fields: [{type: 0, name: "foo", value: "CANARY-field-7"}],
          identity: {username: "CANARY-username-7", passportNumber: "CANARY-passport-7"}},
        {id: id(8), type: 5, folderId: null, name: "SSH key", notes: null, sshKey: {privateKey: "CANARY-key-8"}},
        {id: id(9), type: 99, folderId: null, name: "Future", notes: "CANARY-notes-9", login: login(9),
          future: {token: "CANARY-token-9"}}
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

# Runs `serve` in the background with a terminal that stays open: SERVE is its process ID and its process group.
start_serve() {
  rm "$COUNTERSIGN_TTY_IN"
  mkfifo "$COUNTERSIGN_TTY_IN"
  exec {FEED}<>"$COUNTERSIGN_TTY_IN"
  # Without job control a background command starts with INT and QUIT ignored, which no trap can undo.
  PATH=$BIN /usr/bin/setsid /usr/bin/env --default-signal=INT,QUIT \
    "$BASH" "$ROOT/countersign" serve >>"$OUT" 2>&1 3>&- {FEED}>&- &
  SERVE=$!
}

start_unlocked() {
  start_serve
  tty_feed CANARY-PASSWORD
  wait_for_tty Unlocked
}

# Turns the time limit of 60 s into 2 s.
shorten_timeout() {
  rm "$BIN/timeout"
  # shellcheck disable=SC2016  # expanded by the stub
  printf '#!/bin/bash\n[[ "$1 $2 $3" == "-k 5 60" ]] && exec /usr/bin/timeout -k 5 2 "${@:4}"\n' >"$BIN/timeout"
  chmod +x "$BIN/timeout"
}

edit_db() {
  local db
  db=$(jq "$1" "$FAKE_BW_DB")
  printf '%s\n' "$db" >"$FAKE_BW_DB"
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

# <text> [<times>]
wait_for_tty() {
  local _
  for _ in {1..100}; do
    (($(grep -aoF -- "$1" "$COUNTERSIGN_TTY_OUT" | wc -l) < ${2:-1})) || return 0
    sleep 0.1
  done
  fail "not in the terminal: $1"
}

vault_status() {
  jq -r .status "$FAKE_BW_DB"
}

# [<file>]: the only one that must hold a value.
assert_no_canary() {
  run grep -rlE 'CANARY|Q0FOQVJZ|NBTkFSW|DQU5BUl' \
    "$COUNTERSIGN_STATE_DIR" "$TMPDIR" "$FAKE_LOG" "$FAKE_JOURNAL" "$OUT" "$COUNTERSIGN_TTY_OUT" "$HOME" "$COUNTERSIGN_CONFIG_DIR"
  if [[ ${1-} ]]; then assert_output "$1"; else assert_failure 1; fi
}
