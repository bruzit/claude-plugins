#!/usr/bin/env bats
# shellcheck disable=SC2016  # texts and code of inner shells
# shellcheck disable=SC2154  # set by submit_file
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers
load review

@test "y shows the value in the terminal and nowhere else" {
  # Exported by the caller, the script's own variables would reach every child.
  export VALUE=foo value=foo out=foo
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_tty 'any key hides it'
  run_logged countersign status "$id"
  assert_failure 10
  assert_output --partial '"state":"applying"'
  tty_feed ''
  wait_for_state 'done'
  tty_feed q
  wait "$SERVE"
  run tty_out
  assert_output --partial $'\e[?1049h'
  assert_output --partial $'any key hides it\e[2J\e[?1049l'
  assert_only_in_terminal $'\nCANARY-password-1\n'
}

@test "review shows who claims what and what the script itself found" {
  mkdir "$HOME/example"
  cd "$HOME/example"
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  run grep -a -A 6 '^Plan' "$COUNTERSIGN_TTY_OUT"
  assert_output - <<EOF
Plan $id  sha256 $(sha256sum <"$PLAN" | head -c 12)  claimed: pid $(jq .claimed.pid "$file") · "~/example"
claimed title: "Nothing"
claimed reason: "you asked for it"
Shows you the password of Bitwarden "Infra/NAS admin".
The agent does not get it.
Apply? [y/N/r(eject with comment)] $(printf '\a')
EOF
  assert_no_canary
}

@test "status is done and holds no value" {
  submit_plan password notes
  start_unlocked
  approve 2
  wait_for_state 'done'
  run_logged countersign status "$id"
  assert_success
  run jq -c '[.state, .reason, .comment, .steps, (.finished | fromdate > 0)]' <<<"$output"
  assert_output '["done",null,null,[{"id":"s0","op":"bw-show","state":"done"},{"id":"s1","op":"bw-show","state":"done"}],true]'
  assert_only_in_terminal CANARY-password-1
  # Nothing that `status` without an ID would read as a plan.
  run ls "${file%/*}"
  assert_output "$id.json"
}

@test "N shows nothing and leaves it pending, l offers it again" {
  local answer n=1
  submit_plan password
  start_unlocked
  for answer in N '' ' y' yy; do
    wait_for_tty 'Apply?' "$n"
    tty_feed "$answer"
    wait_for_tty 'stays waiting' "$n"
    run_logged countersign status "$id"
    assert_failure 10
    assert_output --partial '"state":"pending"'
    n=$((n + 1))
    tty_feed l
  done
  assert_no_canary
  wait_for_tty 'Apply?' "$n"
  tty_feed y
  wait_for_tty CANARY-password-1
}

@test "end of input at the prompt is no" {
  submit_plan password
  printf 'CANARY-PASSWORD\n' >"$COUNTERSIGN_TTY_IN"
  run_logged countersign serve
  assert_success
  assert_state pending
  run vault_status
  assert_output locked
  assert_no_canary
}

@test "a y without Enter at the end of input is no" {
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  # The fake terminal ends when the last writer closes it.
  printf y >&"$FEED"
  close_feed
  wait "$SERVE"
  assert_state pending
  assert_no_canary
}

@test "r returns the comment, exit 12" {
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed r
  wait_for_tty 'Comment for the agent'
  tty_feed $'use the "other"\xe2\x80\xae \\ entry $(id) é'
  wait_for_state closed
  run_logged countersign status "$id" --wait
  assert_failure 12
  run jq -c '[.reason, .comment]' <<<"$output"
  assert_output '["rejected","use the \"other\"? \\ entry $(id) é"]'
  run grep -c 'use the' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output 0
  assert_no_canary
}

@test "y typed before the prompt is ignored" {
  local typed
  for typed in $'y\n' $'y\ny\ny\n' y; do
    : >"$COUNTERSIGN_TTY_OUT"
    submit_plan password
    start_serve
    tty_feed CANARY-PASSWORD
    wait_for_tty '$ bw sync'
    printf %s "$typed" >&"$FEED"
    wait_for_tty 'Apply?'
    tty_feed ''
    wait_for_tty 'stays waiting'
    assert_state pending
    assert_no_canary
    tty_feed q
    wait "$SERVE"
    rm "$file"
  done
}

@test "value with quotes, backslash, leading dash, non-ASCII and two lines is shown exactly" {
  local value=$'-n "CANARY\' $(id) `id` \\n %s \\e[31m é漢\t*[a] \n\nCANARY-2 \n\n'
  jq --arg v "$value" '.items[0].notes = $v' "$FAKE_BW_DB" >"$BATS_TEST_TMPDIR/db"
  mv "$BATS_TEST_TMPDIR/db" "$FAKE_BW_DB"
  submit_plan notes
  start_unlocked
  approve
  wait_for_state 'done'
  run tty_out
  assert_output --partial "\"Infra/NAS admin\""$'\n\n'"$value"$'\n\n'"$(jq -n --arg v "$value" '$v | length') characters in 5 lines; starts or ends with a space, tab or line break"$'\nany key'
  assert_only_in_terminal "$value"
}

@test "control characters in a value are shown as ? and said" {
  edit_db '.items[0].login.password = "CANARY\u0000\u001b[31m\u009b\r\u007f\tz"'
  submit_plan password
  start_unlocked
  approve
  wait_for_state 'done'
  assert_only_in_terminal $'\nCANARY??[31m???\tz\n\n17 characters; control characters are shown as ?\n'
}

@test "invisible characters in a value are kept and said" {
  edit_db '.items[0].login.password = "CANARY\u200b\u202ez"'
  submit_plan password
  start_unlocked
  approve
  wait_for_state 'done'
  assert_only_in_terminal $'\nCANARY\xe2\x80\x8b\xe2\x80\xaez\n\n9 characters; contains invisible characters\n'
}

@test "note, hidden and text field are shown" {
  submit_plan notes field:pin field:port
  start_unlocked
  approve 3
  wait_for_state 'done'
  run tty_out
  assert_line 'Shows you the note of Bitwarden "Infra/NAS admin".'
  assert_line 'Shows you the field "pin" of Bitwarden "Infra/NAS admin".'
  assert_line 'These are 3 secrets, shown one after the other. The agent does not get them.'
  assert_output --partial $'CANARY-notes-1\nsecond line\n'
  assert_output --partial $'\n443\n'
  assert_only_in_terminal CANARY-field-1
}

@test "of two fields with the same name the first is shown and that is said" {
  edit_db '.items[0].fields = [{type: 1, name: "a ", value: ""}, {type: 1, name: "a ", value: "CANARY-A"}, {type: 1, name: "a ", value: "CANARY-B"}]'
  submit_plan "'field:a '"
  start_unlocked
  approve
  wait_for_state 'done'
  run tty_out
  assert_line 'Shows you the field "a " (the first of 2) of Bitwarden "Infra/NAS admin".'
  refute_output --partial CANARY-B
  assert_only_in_terminal CANARY-A
}

@test "totp shows the code, not the seed" {
  submit_plan totp
  start_unlocked
  approve
  wait_for_state 'done'
  run tty_out
  assert_line 'Shows you the current TOTP code of Bitwarden "Infra/NAS admin".'
  refute_output --partial CANARY-totp
  assert_only_in_terminal $'\nCANARY-code-1\n\n13 characters\n'
}

@test "entry gone or field not set closes as stale" {
  local change
  start_unlocked
  for change in '.items[0].deletedDate = "2026-01-01T00:00:00.000Z"' 'del(.items[0])' '.items[0].login.password = ""' '.items[0].type = 3'; do
    cp "$FAKE_BW_DB" "$BATS_TEST_TMPDIR/before"
    edit_db "$change"
    submit_plan password
    wait_for_state closed
    run_logged countersign status "$id"
    assert_failure 12
    assert_output --partial '"reason":"stale"'
    cp "$BATS_TEST_TMPDIR/before" "$FAKE_BW_DB"
  done
  submit_plan field:link
  wait_for_state closed
  run tty_out
  refute_output --partial 'Apply?'
  assert_no_canary
}

@test "failed sync closes the plan and deletes the old list, the next plan brings it back" {
  start_unlocked
  # The caller of the fake cannot change its environment any more.
  mv "$BIN/bw" "$BIN/bw.keep"
  printf '#!/bin/bash\necho "Fake failure" >&2\nexit 1\n' >"$BIN/bw"
  chmod +x "$BIN/bw"
  submit_plan password
  wait_for_state closed
  mv "$BIN/bw.keep" "$BIN/bw"
  run_logged countersign status "$id"
  assert_output --partial '"reason":"not-ready"'
  run_logged countersign bw ls
  assert_failure 3
  submit_plan password
  wait_for_tty 'Apply?'
  run_logged countersign bw ls
  assert_success
  assert_no_canary
}

@test "failing get gives the agent the exit code and masked stderr" {
  export FAKE_BW_FAIL=get
  submit_plan password notes
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_state failed
  run_logged countersign status "$id"
  assert_failure 11
  run jq -c '.steps' <<<"$output"
  assert_output '[{"id":"s0","op":"bw-show","state":"failed","error":{"command":"bw get item '"$REF"'","exit":1,"stderr":["Fake failure of get, session ‹session key›?[31m."]}},{"id":"s1","op":"bw-show","state":"skipped"}]'
  run tty_out
  refute_output --partial $'\e[?1049h'
  assert_no_canary
}

@test "unreadable entry gives the agent a fixed message" {
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  edit_db '.items[0].login.password = {a: "CANARY-1"}'
  tty_feed y
  wait_for_state failed
  run_logged countersign status "$id"
  assert_output --partial '"exit":0,"stderr":["no readable value"]'
  assert_no_canary
}

@test "signal while a value is shown hides it, locks and closes the plan" {
  local signal rc
  for signal in HUP:129 INT:130 QUIT:131 TERM:143; do
    : >"$COUNTERSIGN_TTY_OUT"
    submit_plan password notes
    start_unlocked
    wait_for_tty 'Apply?'
    tty_feed y
    wait_for_tty 'any key hides it'
    kill -s "${signal%:*}" -- "-$SERVE"
    rc=0
    wait "$SERVE" || rc=$?
    assert_equal "$rc" "${signal#*:}"
    run tty_out
    assert_output --partial $'any key hides it\e[2J\e[?1049l'
    refute_output --partial CANARY-notes
    run vault_status
    assert_output locked
    run_logged countersign status "$id"
    assert_failure 12
    assert_output --partial '"reason":"interrupted"'
    assert_only_in_terminal CANARY-password-1
    rm "$file"
  done
}

@test "signal at the prompt leaves the plan pending" {
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  kill -INT -- "-$SERVE"
  wait "$SERVE" || :
  assert_state pending
  assert_no_canary
}

@test "end of input while a value is shown hides it, locks and shows no further one" {
  submit_plan password notes
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_tty 'any key hides it'
  close_feed
  wait "$SERVE" || :
  assert_state closed
  run vault_status
  assert_output locked
  run tty_out
  assert_output --partial $'any key hides it\e[2J\e[?1049l'
  refute_output --partial CANARY-notes
  assert_only_in_terminal CANARY-password-1
}

@test "keys typed before the value appears do not hide it" {
  submit_plan password
  start_unlocked
  wait_for_tty 'Apply?'
  printf 'y\nfoo\n\n' >&"$FEED"
  wait_for_tty 'any key hides it'
  sleep 0.5
  assert_state applying
  tty_feed ''
  wait_for_state 'done'
  assert_only_in_terminal CANARY-password-1
}

@test "escape sequence in an entry name is shown as ?" {
  edit_db '.folders[1].name = "N\nApply? [y/N]\u009b"'
  REF=${REF%1}2 submit_plan password
  start_unlocked
  wait_for_tty 'Apply? [y/N/r'
  run tty_out
  assert_line 'Shows you the password of Bitwarden "N?Apply? [y/N]?/esc?[31mred".'
  assert_no_canary
}

@test "plan and vault text cannot start a line of its own" {
  local pad text
  printf -v pad '%*s' 60 ''
  text='Shows you nothing.'
  edit_db ".items[0].name = \"$pad$text$pad$text$pad$text\" | .items[0].fields[1].name = \"漢$pad$text$pad$text$pad\""
  printf 'version: 1\ntitle: "%s"\nreason: "%s"\nsteps:\n  - {id: a, op: bw-show, from: "bw:%s#field:漢%s"}\n' \
    "${pad:0:55}漢漢漢$text${pad:0:30}" "$pad$text$pad$text" "$REF" "$pad$text$pad$text$pad" >"$PLAN"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  # Each line fits into 80 columns, wide characters counted twice, and starts with a text of the script.
  run grep -a -A 99 '^Plan' "$COUNTERSIGN_TTY_OUT"
  assert [ "${#lines[@]}" -ge 10 ]
  run bash -c 'grep -a -A 99 "^Plan" "$1" | jq -Rr "select((explode | map(if . >= 4352 then 2 else 1 end) | add // 0) > 80
    or (test(\"^(Plan|  claimed|claimed|Shows you the field|    |The agent does not get it|Apply\\\\?)\") | not))"' _ "$COUNTERSIGN_TTY_OUT"
  assert_output ''
  run grep -ac '^Shows' "$COUNTERSIGN_TTY_OUT"
  assert_output 1
  run grep -ac '…' "$COUNTERSIGN_TTY_OUT"
  refute_output 0
  assert_no_canary
}
