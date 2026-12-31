#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers

ID=00000000-0000-4000-8000-00000000000

snapshot() {
  jq -c "$1" "$COUNTERSIGN_STATE_DIR/snapshot.json"
}

show() {
  run_logged countersign bw show "bw:$ID$1"
  assert_success
  run jq -c . <<<"$output"
}

assert_no_snapshot() {
  run find "$COUNTERSIGN_STATE_DIR" -name 'snapshot*'
  assert_output ''
}

@test "snapshot holds no canary" {
  start_unlocked
  run snapshot '[keys, (.items | length), .folders[].name]'
  assert_output '[["folders","items"],8,"Infra","Infra/NAS","Home"]'
  assert_no_canary
}

@test "hidden field, password, totp and notes show only set" {
  start_unlocked
  show 1
  assert_output '{"id":"'$ID'1","type":"login","name":"NAS admin","folder_id":"'$ID'a","folder":"Infra","revision":"2026-01-02T00:00:00.000Z","username":"alice","uris":["https://example.com"],"uri_match":["default"],"password":{"secret":true,"set":true},"totp":{"secret":true,"set":true},"notes":{"secret":true,"set":true},"fields":[{"name":"port","type":"text","value":"443"},{"name":"pin","type":"hidden","value":null,"set":true},{"name":"shared","type":"boolean","value":"true"},{"name":"link","type":"linked","value":null,"set":false}]}'
  show 3
  assert_output '{"id":"'$ID'3","type":"login","name":"Router","folder_id":"'$ID'c","folder":"Home","revision":null,"username":null,"uris":[],"uri_match":[],"password":{"secret":true,"set":false},"totp":{"secret":true,"set":false},"notes":{"secret":true,"set":false},"fields":[]}'
  show 4
  assert_output '{"id":"'$ID'4","type":"note","name":"Note","folder_id":"'$ID'c","folder":"Home","revision":null,"notes":{"secret":true,"set":true},"fields":[{"name":"empty","type":"hidden","value":null,"set":false}]}'
  assert_no_canary
}

@test "unknown key and unknown field type show no value" {
  start_unlocked
  show 2
  refute_output --partial newSecretThing
  assert_output --partial '"fields":[{"name":"new","type":"other","value":null,"set":true}]'
  assert_no_canary
}

@test "known key with an unknown shape shows no value" {
  edit_db '.items[0] |= (.name = ["CANARY-1"] | .revisionDate = {a: "CANARY-1"} | .login.username = {a: "CANARY-1"}
    | .login.uris[0].uri = {a: "CANARY-1"} | .fields[0].value = {a: "CANARY-1"} | .fields[1].name = ["CANARY-1"])'
  start_unlocked
  show 1
  assert_output --partial '"name":null'
  assert_output --partial '"uris":[]'
  assert_no_canary
}

@test "card, identity, SSH key and unknown type show only name and folder" {
  start_unlocked
  show 5
  assert_output '{"id":"'$ID'5","type":"card","name":"Card","folder_id":null,"folder":null,"revision":null}'
  show 7
  assert_output '{"id":"'$ID'7","type":"identity","name":"Identity","folder_id":"'$ID'b","folder":"Infra/NAS","revision":null}'
  show 8
  assert_output '{"id":"'$ID'8","type":"sshkey","name":"SSH key","folder_id":null,"folder":null,"revision":null}'
  show 9
  assert_output '{"id":"'$ID'9","type":"other","name":"Future","folder_id":null,"folder":null,"revision":null}'
  assert_no_canary
}

@test "ls lists every entry, trashed entry is left out" {
  start_unlocked
  run_logged countersign bw ls
  assert_success
  assert_output - <<EOF
Infra/
Infra/NAS/
Home/
bw:${ID}1  Infra/NAS admin  alice
bw:${ID}2  Infra/NAS/esc?[31mred  alice
bw:${ID}3  Home/Router
bw:${ID}4  Home/Note
bw:${ID}5  Card
bw:${ID}7  Infra/NAS/Identity
bw:${ID}8  SSH key
bw:${ID}9  Future
EOF
  run_logged countersign bw show "bw:${ID}6"
  assert_failure 1
  assert_output 'countersign: no such entry'
  assert_no_canary
}

@test "ls of a folder includes subfolders" {
  edit_db '.folders += [{id: "d", name: "Infra2"}] | .items[2].folderId = "d"'
  start_unlocked
  run_logged countersign bw ls Infra
  assert_success
  assert_output - <<EOF
Infra/
Infra/NAS/
bw:${ID}1  Infra/NAS admin  alice
bw:${ID}2  Infra/NAS/esc?[31mred  alice
bw:${ID}7  Infra/NAS/Identity
EOF
  run_logged countersign bw ls Infra/NAS/
  assert_line --index 0 Infra/NAS/
  assert_line --index 1 --partial 'bw:'$ID'2'
  assert_equal "${#lines[@]}" 3
  run_logged countersign bw ls missing
  assert_success
  assert_output ''
  assert_no_canary
}

@test "ls shows an empty folder" {
  edit_db '.folders += [{id: "d", name: "Empty"}]'
  start_unlocked
  run_logged countersign bw ls Empty
  assert_success
  assert_output Empty/
  assert_no_canary
}

@test "URL is shown without login and query" {
  edit_db '.items[0].login.uris = ["https://bob:CANARY-1@example.com:8443/a?token=CANARY-1", "https://CANARY@1@example.com#CANARY-1",
    "https://example.com/@bob?a=\nCANARY-1", "example.com?CANARY-1", "", "androidapp://com.example"] | .items[0].login.uris[] |= {uri: .}'
  start_unlocked
  show 1
  assert_output --partial '"uris":["https://example.com:8443/a","https://example.com","https://example.com/@bob","example.com","","androidapp://com.example"]'
  assert_no_canary
}

@test "match detection of each URL is shown by name, an unknown one without its value" {
  edit_db '.items[0].login.uris = ([null, 0, 1, 2, 3, 4, 5, 6, "CANARY-1", {a: "CANARY-1"}] | map({match: ., uri: "https://example.com"}))
    | .items[0].login.uris[1:1] = [{match: 1, uri: null}]'
  start_unlocked
  show 1
  assert_output --partial '"uri_match":["default","base domain","host","starts with","exact","regular expression","never","unknown","unknown","unknown"]'
  assert_no_canary
}

@test "find ignores case and does not search notes" {
  edit_db '.items[0].login.uris = [{uri: "https://foo.example"}, {uri: "https://bar.example"}]'
  start_unlocked
  local text
  for text in 'nas ADMIN' BAR.example; do
    run_logged countersign bw find "$text"
    assert_success
    assert_output "bw:${ID}1  Infra/NAS admin  alice"
  done
  run_logged countersign bw find ALICE
  assert_equal "${#lines[@]}" 2
  for text in 'second line' canary 443 '") or true or ("'; do
    run countersign bw find "$text"
    assert_success
    assert_output ''
  done
  assert_no_canary
}

@test "escape sequence is shown as ?" {
  edit_db '.items[0] |= (.name = "a\nbw:b\u009bc" | .login.username = "\u202ed" | .fields[0].name = "\u001b]0;e")
    | .folders[0].name = "f\tg"'
  start_unlocked
  run_logged countersign bw ls
  assert_line --index 0 f?g/
  assert_line --index 3 "bw:${ID}1  f?g/a?bw:b?c  ?d"
  assert_equal "${#lines[@]}" 11
  show 1
  assert_output --partial '"name":"a?bw:b?c"'
  assert_output --partial '"folder":"f?g"'
  assert_output --partial '"username":"?d"'
  assert_output --partial '"name":"?]0;e"'
  assert_no_canary
}

@test "snapshot has mode 600" {
  start_unlocked
  run stat -c %a "$COUNTERSIGN_STATE_DIR" "$COUNTERSIGN_STATE_DIR/snapshot.json"
  assert_output $'700\n600'
  assert_no_canary
}

@test "snapshot is gone after q" {
  start_unlocked
  assert [ -e "$COUNTERSIGN_STATE_DIR/snapshot.json" ]
  tty_feed q
  wait "$SERVE"
  assert_no_snapshot
  assert_no_canary
}

@test "snapshot is gone after a signal, also when the lock fails" {
  local signal
  export FAKE_BW_FAIL=lock
  for signal in HUP INT QUIT TERM; do
    : >"$COUNTERSIGN_TTY_OUT"
    start_unlocked
    assert [ -e "$COUNTERSIGN_STATE_DIR/snapshot.json" ]
    kill -s "$signal" -- "-$SERVE"
    wait "$SERVE" || :
    assert_no_snapshot
    edit_db '.status = "locked"'
  done
  assert_no_canary
}

@test "left-over snapshot of a killed serve is deleted at start, also when unlock fails" {
  start_unlocked
  kill -KILL "$SERVE"
  wait "$SERVE" || :
  assert [ -e "$COUNTERSIGN_STATE_DIR/snapshot.json" ]
  touch "$COUNTERSIGN_STATE_DIR/snapshot.tmp"
  exec {FEED}>&-
  COUNTERSIGN_TTY_IN=$BATS_TEST_TMPDIR/missing run_logged countersign serve
  assert_output 'countersign: no terminal'
  assert_no_snapshot
  touch "$COUNTERSIGN_STATE_DIR/snapshot.json"
  COUNTERSIGN_TTY_IN=/dev/null run_logged countersign serve
  assert_output 'countersign: Bitwarden is not unlocked'
  assert_no_snapshot
  assert_no_canary
}

@test "left-over snapshot of a killed serve is not shown" {
  start_unlocked
  kill -KILL "$SERVE"
  wait "$SERVE" || :
  assert [ -e "$COUNTERSIGN_STATE_DIR/snapshot.json" ]
  run_logged countersign bw ls
  assert_failure 3
  assert_output 'countersign: serve is not running or not unlocked yet'
  assert_no_canary
}

@test "show accepts the reference of a field" {
  local field
  start_unlocked
  for field in password 'field:a#b'; do
    run_logged countersign bw show "bw:${ID}1#$field"
    assert_success
    assert_output --partial '"name": "NAS admin"'
  done
  run_logged countersign bw show "#bw:${ID}1"
  assert_failure 1
  assert_no_canary
}

@test "second serve leaves the snapshot alone" {
  start_unlocked
  COUNTERSIGN_TTY_OUT=/dev/null run_logged countersign serve
  assert_output 'countersign: already running'
  assert [ -e "$COUNTERSIGN_STATE_DIR/snapshot.json" ]
  assert_no_canary
}

@test "failed sync or list leaves no snapshot and locks" {
  local command
  for command in sync list; do
    tty_feed CANARY-PASSWORD q
    FAKE_BW_FAIL=$command run_logged countersign serve
    assert_failure 1
    assert_output 'countersign: cannot read Bitwarden'
    assert_no_snapshot
    run vault_status
    assert_output locked
  done
  assert_no_canary
}

@test "unreadable list shows no part of it" {
  edit_db '.items[0].login = "CANARY-1"'
  tty_feed CANARY-PASSWORD q
  run_logged countersign serve
  assert_failure 1
  assert_output 'countersign: cannot read Bitwarden'
  assert_no_snapshot
  assert_no_canary
}

@test "hanging sync is stopped, Ctrl-C then locks" {
  local rc=0
  shorten_timeout
  export FAKE_BW_HANG=sync
  tty_feed CANARY-PASSWORD q
  run_logged countersign serve
  assert_failure 1
  run tty_out
  assert_line '  exit   124'
  run vault_status
  assert_output locked

  : >"$COUNTERSIGN_TTY_OUT"
  start_serve
  tty_feed CANARY-PASSWORD
  # shellcheck disable=SC2016
  wait_for_tty '$ bw sync'
  kill -INT -- "-$SERVE"
  wait "$SERVE" || rc=$?
  assert_equal "$rc" 130
  run vault_status
  assert_output locked
  assert_no_snapshot
  assert_no_canary
}

@test "terminal closed during a list leaves no bw behind" {
  local rc=0
  shorten_timeout
  export FAKE_BW_HANG=list
  start_serve
  tty_feed CANARY-PASSWORD
  # shellcheck disable=SC2016
  wait_for_tty '$ bw list folders'
  kill -HUP -- "-$SERVE"
  wait "$SERVE" || rc=$?
  assert_equal "$rc" 129
  # An orphan would still hold the lock file.
  run /usr/bin/flock -n "$COUNTERSIGN_STATE_DIR/serve.lock" true
  assert_success
  run vault_status
  assert_output locked
  assert_no_snapshot
  assert_no_canary
}

@test "without serve exit 3" {
  local args
  for args in ls 'ls Infra' 'find foo' "show bw:${ID}1"; do
    # shellcheck disable=SC2086
    run_logged countersign bw $args
    assert_failure 3
    assert_output 'countersign: serve is not running or not unlocked yet'
  done
  run grep '^bw' "$FAKE_LOG"
  assert_output ''
  assert_no_canary
}

@test "wrong arguments show the usage" {
  local args
  for args in '' bw 'bw find' 'bw show' 'bw ls a b' 'bw list items' 'serve now' submit 'submit a b' \
    'status 00000000 5' 'status 00000000 --wait 1 2'; do
    # shellcheck disable=SC2086
    run_logged countersign $args
    assert_failure 1
    assert_output --partial 'usage: countersign serve'
  done
}
