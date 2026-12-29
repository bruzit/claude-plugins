#!/usr/bin/env bats
# shellcheck disable=SC2016  # texts and code of inner shells
# shellcheck disable=SC2154  # set by submit_file
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers
load review
load target

# <path> [<field>]: one more step
file_step() {
  printf '  - {id: %s, op: file-write, path: "%s", from: "bw:%s#%s"}\n' "s$((++STEPS))" "$1" "$REF" "${2:-notes}" >>"$PLAN"
}

file_plan() {
  STEPS=0
  printf 'version: 1\ntitle: foo\nsteps:\n' >"$PLAN"
  file_step "$@"
}

key_project() {
  project key.pem
  allow file-write "$HOME/*/*.pem"
}

# <expected content, as for printf %b>
assert_target() {
  run cmp <(printf '%b' "$1") "$TARGET"
  assert_success
}

@test "writes a new file: review, mode, state and audit" {
  key_project
  file_plan "$TARGET"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  assert [ ! -e "$TARGET" ]
  run unwrapped
  assert_line "Writes all of the note of Bitwarden \"Infra/NAS admin\" to \"$TARGET\", a new file."
  assert_line 'The agent learns only the path, but all that runs as you can read a file.'
  refute_output --partial 'lost for good'
  assert_line "$ git check-ignore -q -- $TARGET"
  tty_feed y
  wait_for_state 'done'
  assert_target 'CANARY-notes-1\nsecond line\n'
  run stat -c %a "$TARGET"
  assert_output 600
  run_logged countersign status "$id"
  assert_success
  run jq -c .steps <<<"$output"
  assert_output "[{\"id\":\"s1\",\"op\":\"file-write\",\"state\":\"done\",\"path\":\"$TARGET\"}]"
  run jq -c 'select(.event == "writing") | [.step, .op, .refs, .path]' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output "[\"s1\",\"file-write\",[\"bw:$REF#notes\"],\"$TARGET\"]"
  assert_files .git .gitignore key.pem
  run tty_out
  refute_output --partial 'the value'
  assert_no_canary "$TARGET"
}

@test "replaces the whole file, says its size and not what it holds" {
  key_project
  printf 'CANARY\r\n\xff é\n' >"$TARGET"
  chmod 644 "$TARGET"
  file_plan "$TARGET"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_line "Writes all of the note of Bitwarden \"Infra/NAS admin\" to \"$TARGET\" and replaces the whole file, now 13 bytes."
  assert_line 'What the file holds now is lost for good.'
  tty_feed y
  wait_for_state 'done'
  assert_target 'CANARY-notes-1\nsecond line\n'
  run stat -c %a "$TARGET"
  assert_output 600
  assert_no_canary "$TARGET"
}

# One file per value: exact but for the line breaks at the end.
check_bytes() {
  local n values=(
    'CANARY' 'CANARY\n'
    'CANARY\n' 'CANARY\n'
    'CANARY\n\n\n' 'CANARY\n'
    'CANARY\r\nb\r\n' 'CANARY\r\nb\r\n'
    'CANARY\r\nb\r\n\n\r\n' 'CANARY\r\nb\r\n'
    'CANARY\r\nb' 'CANARY\r\nb\n'
    '\n\n CANARY\n\n\tb \t' '\n\n CANARY\n\n\tb \t\n'
    '-n' '-n\n'
    '$HOME `id` '\''"\\\\ %s \\\\n &x' '$HOME `id` '\''"\\\\ %s \\\\n &x\n'
    'x' 'x\n'
    '\xc3\xa9\xe6\xbc\xa2\xe2\x80\x8b\xf0\x9f\x94\x91' '\xc3\xa9\xe6\xbc\xa2\xe2\x80\x8b\xf0\x9f\x94\x91\n'
  )
  file_plan "$DIR/0.pem" field:0
  edit_db '.items[0].fields = []'
  for ((n = 0; n < ${#values[@]}; n += 2)); do
    ((n == 0)) || file_step "$DIR/$n.pem" "field:$n"
    printf '%b' "${values[n]}" >"$BATS_TEST_TMPDIR/value"
    jq --rawfile value "$BATS_TEST_TMPDIR/value" --arg name "$n" '.items[0].fields += [{type: 1, $name, $value}]' \
      "$FAKE_BW_DB" >"$BATS_TEST_TMPDIR/new.json"
    mv "$BATS_TEST_TMPDIR/new.json" "$FAKE_BW_DB"
  done
  run_plan 'done'
  for ((n = 0; n < ${#values[@]}; n += 2)); do
    TARGET=$DIR/$n.pem assert_target "${values[n + 1]}"
    rm "${DIR:?}/${n:?}.pem"
  done
  assert_no_canary
}

@test "every byte of the value is written, with one line break at the end" {
  key_project
  check_bytes
}

@test "every byte of the value is written in the C locale too" {
  export LC_ALL=C
  key_project
  check_bytes
}

@test "long value is written whole" {
  key_project
  edit_db '.items[0].notes = "CANARY" + ([range(3000) | "line \(.)"] | join("\n"))'
  file_plan "$TARGET"
  run_plan 'done'
  run cmp <(jq -r '.items[0].notes' "$FAKE_BW_DB") "$TARGET"
  assert_success
  assert_no_canary "$TARGET"
}

@test "value with another control character, or blank, is refused" {
  local value problem
  edit_db '.status = "unlocked"'
  mkdir -p "$COUNTERSIGN_STATE_DIR/spool/work"
  while IFS='|' read -r value problem; do
    edit_db ".items[0].notes = \"$value\""
    PATH=$BIN run "$BASH" -c 'STATE=$COUNTERSIGN_STATE_DIR; . "$1/lib/common.sh"; . "$1/lib/bw.sh"
      exec {TTY_OUT}>>"$COUNTERSIGN_TTY_OUT"
      SESSION=CANARY-SESSION
      bw_value file "bw:$2#notes"; printf "%s|%s|%s" "$?" "$VALUE" "$VALUE_NOTE"' _ "$ROOT" "$REF"
    assert_output "0||the value $problem"
  done <<'EOF'
CANARY\u0000|has a control character other than line breaks and tabs
CANARY\n\u001b[31m|has a control character other than line breaks and tabs
CANARY\u0085b|has a control character other than line breaks and tabs
CANARY\rb\n|has a control character other than line breaks and tabs
CANARY\r|has a control character other than line breaks and tabs
CANARY\r\r\n|has a control character other than line breaks and tabs
\n|is blank
 \r\n\t\n|is blank
EOF
  assert_no_canary
}

@test "value that is refused leaves the file alone" {
  key_project
  printf 'old' >"$TARGET"
  chmod 644 "$TARGET"
  edit_db '.items[0].notes = "CANARY\u0000\nb"'
  file_plan "$TARGET"
  run_plan failed
  assert_error "$TARGET: the value has a control character other than line breaks and tabs"
  run stat -c '%a %s' "$TARGET"
  assert_output '644 3'
  assert_files .git .gitignore key.pem
  assert_no_canary
}

@test "what is odd about a value is said" {
  key_project
  edit_db '.items[0].notes = " CANARY\u200b\r\nb\r\n"'
  file_plan "$TARGET"
  run_plan 'done'
  run tty_out
  assert_line "$TARGET: the value starts or ends with a space, tab or line break; contains invisible characters; has Windows line breaks (CRLF), they are kept"
  assert_no_canary "$TARGET"
}

@test "failing bw gives the agent the exit code and masked stderr" {
  key_project
  export FAKE_BW_FAIL=get
  file_plan "$TARGET"
  run_plan failed
  assert_error 'Fake failure of get, session ‹session key›'
  run jq -c '.steps[0].error | [.command, .exit]' "$file"
  assert_output "[\"bw get item $REF\",1]"
  assert_files .git .gitignore
  assert_no_canary
}

@test "path allowed for one step type is not allowed for the other" {
  key_project
  TARGET=$DIR/.env.plan
  allow env-write "$TARGET"
  file_plan "$TARGET"
  refused "$TARGET: $COUNTERSIGN_CONFIG_DIR/config.yaml does not allow this path"
  assert_output --partial "file-write: {paths: [\"$TARGET\"]}"
  allow file-write "$TARGET"
  submit_file
  allow env-write "$TARGET"
  start_unlocked
  assert_not_ready 'step 1: '"$COUNTERSIGN_CONFIG_DIR"'/config.yaml does not allow this path'
  allow file-write "$TARGET"
  printf 'version: 1\ntitle: foo\nsteps:\n  - {id: a, op: env-write, path: "%s", values: {A: {literal: a}}}\n' "$TARGET" >"$PLAN"
  refused "env-write: {paths: [\"$TARGET\"]}"
  assert_no_canary
}

@test "config of file-write is read as strictly" {
  local text
  key_project
  file_plan "$TARGET"
  while IFS= read -r text; do
    echo "$text" >"$COUNTERSIGN_CONFIG_DIR/config.yaml"
    refused 'the config: file-write'
  done <<'EOF'
file-write: [a]
file-write: {}
file-write: {paths: /a}
file-write: {paths: [a]}
{env-write: {paths: [/a]}, file-write: {paths: [/a], foo: bar}}
EOF
  assert_no_canary
}

@test "plan is checked at submit" {
  local path
  key_project
  mkdir "$DIR/dir.pem"
  ln -s "$DIR" "$HOME/link"
  ln -s missing "$DIR/link.pem"
  for path in key.pem "$DIR/../example/key.pem" "$DIR/*.pem"; do
    file_plan "$path"
    refused 'step 1: path must be absolute'
  done
  file_plan "$HOME/key.pem"
  refused "$HOME/key.pem: $COUNTERSIGN_CONFIG_DIR/config.yaml does not allow this path"
  file_plan "$HOME/link/key.pem"
  refused 'the directory is missing or its path has a symbolic link'
  for path in dir.pem link.pem; do
    file_plan "$DIR/$path"
    refused 'the target is not a regular file'
  done
  touch "$TARGET"
  git -C "$DIR" add -f "$TARGET"
  file_plan "$TARGET"
  refused 'Git tracks the target or does not ignore it'
  file_plan "$DIR/a.pem" username
  refused 'step 1: from must be'
  printf 'version: 1\ntitle: foo\nsteps:\n  - {id: a, op: file-write, path: /a, from: [a], literal: a, values: {}}\n' >"$PLAN"
  refused 'step 1: from must be'
  assert_output --partial 'step 1: unknown key: literal'
  assert_output --partial 'step 1: unknown key: values'
  file_plan "$DIR/a.pem"
  printf '  - {id: a, op: env-write, path: "%s", values: {A: {literal: a}}}\n' "$DIR/a.pem" >>"$PLAN"
  refused "path $DIR/a.pem: used more than once"
  assert_no_canary
}

@test "target changed or no longer ignored after the review fails the step" {
  key_project
  file_plan "$TARGET"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  printf 'new' >"$TARGET"
  tty_feed y
  wait_for_state failed
  assert_error 'the target changed after the review'
  run cat "$TARGET"
  assert_output new
  submit_file
  wait_for_tty 'Apply?' 2
  : >"$DIR/.gitignore"
  tty_feed y
  wait_for_state failed
  assert_error 'does not ignore it'
  run cat "$TARGET"
  assert_output new
  assert_files .git .gitignore key.pem
  assert_no_canary
}

@test "target that cannot be compared closes the plan" {
  key_project
  printf 'CANARY\0' >"$TARGET"
  start_unlocked
  file_plan "$TARGET"
  submit_file
  assert_not_ready 'step 1: the target holds a NUL byte'
  assert_no_canary "$TARGET"
}

@test "a plan can write env and key files" {
  key_project
  printf 'file-write: {paths: ["%s"]}\nenv-write: {paths: ["%s"]}\n' "$HOME/*/*.pem" "$HOME/*/.env.*" \
    >"$COUNTERSIGN_CONFIG_DIR/config.yaml"
  printf 'old\n' >"$DIR/b.pem"
  file_plan "$TARGET"
  printf '  - {id: env, op: env-write, path: "%s", values: {A: {from: "bw:%s#password"}}}\n' "$DIR/.env.plan" "$REF" >>"$PLAN"
  file_step "$DIR/b.pem" field:pin
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_line --partial "to \"$TARGET\", a new file."
  assert_line "Writes \"$DIR/.env.plan\", a new file:"
  assert_line --partial "to \"$DIR/b.pem\" and replaces the whole file, now 4 bytes."
  assert_line 'The agent learns only path and names, but all that runs as you can read a file.'
  tty_feed y
  wait_for_state 'done'
  assert_target 'CANARY-notes-1\nsecond line\n'
  TARGET=$DIR/b.pem assert_target 'CANARY-field-1\n'
  TARGET=$DIR/.env.plan assert_target 'A=CANARY-password-1\n'
  assert_files .env.plan .git .gitignore b.pem key.pem
  rm "${DIR:?}/b.pem" "${DIR:?}/.env.plan"
  assert_no_canary "$TARGET"
}

@test "failed step leaves its file and skips the next" {
  key_project
  file_plan "$TARGET"
  file_step "$DIR/b.pem" field:pin
  file_step "$DIR/c.pem"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  edit_db '.items[0].fields = []'
  tty_feed y
  wait_for_state failed
  assert_error "$DIR/b.pem: no readable value"
  run jq -c '[.steps[].state]' "$file"
  assert_output '["done","failed","skipped"]'
  assert_files .git .gitignore key.pem
  assert_no_canary "$TARGET"
}

@test "without an audit record nothing is written" {
  key_project
  rm "${BIN:?}/jq"
  # Only the record of the write fails.
  printf '#!/bin/bash\n[[ $* != *"--arg event writing"* ]] || exit 1\nexec /usr/bin/jq "$@"\n' >"$BIN/jq"
  chmod +x "$BIN/jq"
  file_plan "$TARGET"
  run_plan failed
  assert_error 'the audit log cannot be written'
  assert_files .git .gitignore
  assert_no_canary
}

@test "full disk leaves the old file and no value elsewhere" {
  key_project
  printf 'old' >"$TARGET"
  edit_db '.items[0].notes = "CANARY" * 5000'
  file_plan "$TARGET"
  submit_file
  # A limit on the size of a file stands in for the full disk; only the target is to reach it.
  trap '' XFSZ
  start_unlocked
  wait_for_tty 'Apply?'
  : >"$FAKE_LOG"
  /usr/bin/prlimit --pid "$SERVE" --fsize=20000
  tty_feed y
  wait_for_state failed
  assert_error 'the new file cannot be written: File too large'
  run cat "$TARGET"
  assert_output old
  assert_files .git .gitignore key.pem
  assert_no_canary
}

@test "signal during the write leaves a whole file and no temporary one" {
  key_project
  rm "${BIN:?}/mv"
  printf '#!/bin/bash\n[[ $* != *key.pem* ]] || { /usr/bin/stat -c %%a ./key.*.pem >"%s/mode"; /usr/bin/touch "%s/moving"; /usr/bin/sleep 1; }\nexec /usr/bin/mv "$@"\n' \
    "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR" >"$BIN/mv"
  chmod +x "$BIN/mv"
  file_plan "$TARGET"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  timeout 10 bash -c 'until [[ -e $1/moving ]]; do sleep 0.05; done' _ "$BATS_TEST_TMPDIR"
  kill -s TERM -- "-$SERVE"
  wait "$SERVE" || :
  assert_target 'CANARY-notes-1\nsecond line\n'
  run cat "$BATS_TEST_TMPDIR/mode"
  assert_output 600
  assert_files .git .gitignore key.pem
  assert_no_canary "$TARGET"
  run vault_status
  assert_output locked
}

@test "variables of the caller do not export a value" {
  key_project
  printf 'CANARY\n' >"$TARGET"
  export VALUE=a VALUE_NOTE=a NEW=a SEEN=a FACTS=a content=a PROBLEM=a problem=a ref=a ALLOWED=a
  file_plan "$TARGET"
  run_plan 'done'
  assert_target 'CANARY-notes-1\nsecond line\n'
  assert_no_canary "$TARGET"
}

@test "long path cannot start a line of its own" {
  local pad
  key_project
  printf -v pad '%*s' 70 ''
  mkdir "$HOME/a${pad}Apply! (y"
  file_plan "$HOME/a${pad}Apply! (y/key.pem"
  submit_file
  start_unlocked
  wait_for_tty 'Apply? [y/N/r'
  run bash -c 'grep -a -A 99 "^Plan" "$1" | grep -avE "^(Plan|  claimed|claimed|Writes all|    |The agent learns|Apply\\? \\[y/N/r)"' _ "$COUNTERSIGN_TTY_OUT"
  assert_output ''
  assert_no_canary
}

@test "temporary file is ignored like the target" {
  key_project
  rm "$BIN/mv"
  printf '#!/bin/bash\n[[ ${@: -1} == ./key.pem ]] || exec /usr/bin/mv "$@"\n/usr/bin/ls -A >"%s"\n/usr/bin/git status --porcelain >>"%s"\nexit 1\n' \
    "$BATS_TEST_TMPDIR/seen" "$BATS_TEST_TMPDIR/seen" >"$BIN/mv"
  chmod +x "$BIN/mv"
  file_plan "$TARGET"
  run_plan failed
  run cat "$BATS_TEST_TMPDIR/seen"
  assert_line --index 2 --regexp '^key\..{6}\.pem$'
  assert_line --index 3 '?? .gitignore'
  assert_equal "${#lines[@]}" 4
  assert_files .git .gitignore
  assert_no_canary
}
