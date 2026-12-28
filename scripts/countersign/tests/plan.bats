#!/usr/bin/env bats
# shellcheck disable=SC2016  # sed scripts and code of inner shells
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers

REF=bw:00000000-0000-4000-8000-000000000001
VALID=$BATS_TEST_DIRNAME/plans/valid.yaml
PLAN=$BATS_TEST_TMPDIR/plan.yaml

# Writes a plan with one step, whose lines are the arguments.
plan() {
  printf 'version: 1\ntitle: foo\nsteps:\n  - id: a\n' >"$PLAN"
  printf '    %s\n' "$@" >>"$PLAN"
}

submit() {
  run_logged countersign submit "$PLAN"
}

submit_valid() {
  run_logged countersign submit "$VALID"
  assert_success
  id=${lines[0]}
  file=$COUNTERSIGN_STATE_DIR/spool/state/$id.json
}

edit_state() {
  jq "$1" "$file" >"$BATS_TEST_TMPDIR/state.json"
  mv "$BATS_TEST_TMPDIR/state.json" "$file"
}

assert_empty_spool() {
  run find "$COUNTERSIGN_STATE_DIR" ! -type d
  assert_output ''
}

assert_refused() {
  assert_failure 1
  assert_output --partial "$1"
  assert_empty_spool
}

# Changes the valid plan with a sed script.
refuses() {
  sed "$1" "$VALID" >"$PLAN"
  ! cmp -s "$VALID" "$PLAN" || fail "changes nothing: $1"
  submit
  assert_refused "$2"
}

@test "valid plan is submitted, status exits 10" {
  local id file
  submit_valid
  assert_equal "${#lines[@]}" 2
  assert_regex "$id" '^[0-9a-f]{8}$'
  assert_line --index 1 --partial 'serve is not running'
  run cmp "$VALID" "$COUNTERSIGN_STATE_DIR/spool/pending/$id.yaml"
  assert_success
  run stat -c %a "$COUNTERSIGN_STATE_DIR" "$COUNTERSIGN_STATE_DIR"/spool{,/pending,/state} "$file" \
    "$COUNTERSIGN_STATE_DIR/spool/pending/$id.yaml"
  assert_output $'700\n700\n700\n700\n600\n600'
  run ls -A "$COUNTERSIGN_STATE_DIR/spool"
  assert_output $'pending\nstate'
  run_logged countersign status "$id"
  assert_failure 10
  run jq -c --arg id "$id" --arg sha "$(sha256sum <"$VALID")" --arg cwd "$PWD" '
    .id == $id, .sha256 + "  -" == $sha, .claimed.cwd == $cwd, .claimed.pid > 0, (now - (.submitted | fromdate) | . >= 0 and . < 60),
    [.state, .reason, .comment, .finished, .steps]' <<<"$output"
  assert_output $'true\ntrue\ntrue\ntrue\ntrue\n["pending",null,null,null,[{"id":"nas","op":"bw-show","state":"pending"}]]'
  assert_no_canary
}

@test "every kind of reference is accepted" {
  local field
  for field in password totp notes 'field:a "b" #c é'; do
    plan 'op: bw-show' "from: '$REF#$field'"
    submit
    assert_success
  done
}

@test "submit says nothing more while serve runs" {
  start_unlocked
  run_logged countersign submit "$VALID"
  assert_success
  assert_equal "${#lines[@]}" 1
  assert_no_canary
}

@test "two checks at once do not take each other for serve" {
  local lock
  exec {lock}>"$COUNTERSIGN_STATE_DIR/serve.lock"
  /usr/bin/flock -s "$lock"
  run_logged countersign submit "$VALID"
  assert_success
  assert_output --partial 'serve is not running'
}

@test "version must be 1" {
  refuses '/^version/d' 'version: must be 1'
  refuses 's/^version: 1/version: 2/' 'version: must be 1'
  refuses 's/^version: 1/version: 01/' 'version: must be 1'
}

@test "title has 1 to 120 characters" {
  refuses '/^title/d' 'title: must have 1 to 120 characters'
  refuses 's/^title: .*/title:/' 'title: must have'
  refuses 's/^title: .*/title: [foo]/' 'title: must have'
  refuses "s/^title: .*/title: $(printf 'é%.0s' {1..121})/" 'title: must have'
  sed "s/^title: .*/title: $(printf 'é%.0s' {1..120})/" "$VALID" >"$PLAN"
  submit
  assert_success
}

@test "reason is optional and has 1 to 200 characters" {
  refuses 's/^reason: .*/reason: {a: b}/' 'reason: must have'
  refuses 's/^reason: .*/reason:/' 'reason: must have'
  refuses "s/^reason: .*/reason: $(printf 'a%.0s' {1..201})/" 'reason: must have'
  sed "s/^reason: .*/reason: $(printf 'é%.0s' {1..200})/" "$VALID" >"$PLAN"
  submit
  assert_success
  sed '/^reason/d' "$VALID" >"$PLAN"
  submit
  assert_success
}

@test "a plan has 1 to 50 steps" {
  local n step
  refuses '/^steps/,$d' 'steps: must be a list of 1 to 50'
  refuses '/^steps/,$c steps: []' 'steps: must be'
  refuses '/^steps/,$c steps: {a: b}' 'steps: must be'
  refuses '/^steps/,$c steps: [foo]' 'step 1: must be a mapping'
  plan 'op: bw-show' "from: $REF#password"
  for n in {2..50}; do
    step+="  - {id: a$n, op: bw-show, from: '$REF#password'}"$'\n'
  done
  printf %s "$step" >>"$PLAN"
  submit
  assert_success
  rm -r "$COUNTERSIGN_STATE_DIR/spool"
  printf "  - {id: b, op: bw-show, from: '%s#password'}\n" "$REF" >>"$PLAN"
  submit
  assert_refused 'steps: must be'
}

@test "step ID is well-formed and unique" {
  local id
  for id in Nas 1nas na-s '' "a$(printf 'b%.0s' {1..31})"; do
    refuses "s/id: nas/id: $id/" 'step 1: id must match'
  done
  refuses '$a \  - {id: nas, op: bw-show, from: "'"$REF"'#totp"}' 'id nas: used more than once'
}

@test "op must be known" {
  refuses 's/op: .*/op: exec/' 'step 1: unknown op'
  refuses '/op: /d' 'step 1: unknown op'
}

@test "unknown key is refused" {
  refuses '1a foo: bar' 'unknown key: foo'
  refuses 's/^    op/    foo: bar\n&/' 'step 1: unknown key: foo'
}

@test "from must be a reference of a field" {
  local from
  for from in password "$REF" "$REF#" "$REF#username" "$REF#field:" "$REF#passwords" "x$REF#password" \
    "${REF^^}#password" bw:../../x#password "bw:x$REF#notes"; do
    plan 'op: bw-show' "from: '$from'"
    submit
    assert_refused 'step 1: from must be'
  done
  plan 'op: bw-show'
  submit
  assert_refused 'step 1: from must be'
}

@test "control or invisible character is refused and not printed" {
  local char
  for char in 200b 202e 2028 feff 00ad; do
    refuses "s/^title: .*/title: \"a\\\\u${char}b\"/" 'invisible character'
  done
  refuses 's/^title: .*/title: "a\\e[31mb"/' 'control or invisible character'
  refuses 's/^reason: .*/reason: "a\\nb"/' 'control or invisible character'
  refuses 's/^reason: .*/reason: "a\\u009bb"/' 'control or invisible character'
  refuses 's/#password/#field:a\\tb"/; s/from: /&"/' 'control or invisible character'
  refuses '1a "a\\e[31mb": c' 'unknown key: a?[31mb'
  refute_output --partial $'\e'
}

@test "duplicate key, anchor, tag and second document are refused" {
  refuses '1a title: foo' 'duplicate key: title'
  refuses 's/^    op.*/&\n    "op": bw-show/' 'duplicate key: op'
  refuses '1a 7: a\n"7": b' 'duplicate key: 7'
  refuses 's/^title: /&\&a /' 'anchors'
  refuses 's/^title: .*/\&a title: foo/' 'anchors'
  refuses 's/^title: /&\&a /; s/^reason: .*/reason: *a/' 'anchors'
  refuses 's/^title: /&!!str /' 'tags'
  refuses 's/^title: \(.*\)/title: !foo "\1"/' 'tags'
  refuses 's/^steps:/& !foo/' 'tags'
  refuses '$a ---\ntitle: foo' 'one document'
  refuses '$a ---' 'one document'
}

@test "merge key and key that is no text are refused" {
  refuses 's/^title: .*/<<: {title: foo}/' 'keys must be'
  refuses 's/^title: .*/"<<": {title: foo}/' 'keys must be'
  refuses '1a ? [a, b]\n: c' 'keys must be'
}

@test "aliases that multiply are refused at once" {
  local n
  echo 'a0: &a0 [x, x, x, x, x, x, x, x, x]' >"$PLAN"
  for n in {1..12}; do
    printf 'a%s: &a%s [%s]\n' "$n" "$n" "$(printf "*a$((n - 1)), %.0s" {1..9})" >>"$PLAN"
  done
  SECONDS=0
  submit
  assert_refused anchors
  assert [ "$SECONDS" -lt 5 ]
}

@test "plan that nests too deeply is refused in time" {
  printf '[%.0s' {1..9000} >"$PLAN"
  printf ']%.0s' {1..9000} >>"$PLAN"
  SECONDS=0
  submit
  assert_refused 'not readable as YAML'
  assert [ "$SECONDS" -lt 20 ]
}

@test "what is no mapping or no YAML is refused" {
  local text
  for text in '' '# foo' foo '[a]' '~'; do
    printf %s "$text" >"$PLAN"
    submit
    assert_refused 'the plan must be a mapping'
  done
  for text in 'a: [' 'a: \xff' 'a: b\0c' 'a: *b'; do
    printf '%b' "$text" >"$PLAN"
    submit
    assert_refused 'not readable as YAML'
  done
}

@test "a broken plan gives at most 20 short lines" {
  { cat "$VALID"; printf 'x%s: 1\n' {1..100}; printf 'y%.0s' {1..5000}; echo ': 1'; } >"$PLAN"
  submit
  assert_failure 1
  assert_equal "${#lines[@]}" 21
  assert [ "${#output}" -lt 5000 ]
}

@test "file over 64 KiB is refused before it is parsed" {
  { cat "$VALID"; printf '#%.0s' {1..65536}; } >"$PLAN"
  submit
  assert_refused 'larger than 64 KiB'
  run grep '^yq' "$FAKE_LOG"
  assert_output ''
  /usr/bin/truncate -s 65536 "$PLAN"
  submit
  assert_success
}

@test "only a regular file is read" {
  mkfifo "$BATS_TEST_TMPDIR/fifo"
  local file
  for file in fifo missing .; do
    run_logged /usr/bin/timeout 5 "$BASH" -c 'PATH=$1 exec "$BASH" "$2/countersign" submit "$3"' _ "$BIN" "$ROOT" \
      "$BATS_TEST_TMPDIR/$file"
    assert_refused 'not a regular file'
  done
  run_logged countersign submit /dev/zero
  assert_refused 'not a regular file'
}

@test "file changed during submit: stored, hashed and validated bytes are the same" {
  local id file
  cp "$VALID" "$PLAN"
  rm "$BIN/yq"
  printf '#!/bin/bash\necho "title: changed" >"$PLAN"\nexec "$(PATH=/usr/bin:/usr/local/bin type -P yq)" "$@"\n' >"$BIN/yq"
  chmod +x "$BIN/yq"
  export PLAN
  submit
  assert_success
  id=${lines[0]}
  run cat "$PLAN"
  assert_output 'title: changed'
  run cmp "$VALID" "$COUNTERSIGN_STATE_DIR/spool/pending/$id.yaml"
  assert_success
  run jq -r .sha256 "$COUNTERSIGN_STATE_DIR/spool/state/$id.json"
  assert_output "$(sha256sum <"$VALID" | cut -d' ' -f1)"
}

@test "wrong or missing yq is refused" {
  rm "$BIN/yq"
  run_logged countersign submit "$VALID"
  assert_refused 'needs yq 4 from https://github.com/mikefarah/yq'
  printf '#!/bin/bash\necho yq 3.1.0\n' >"$BIN/yq"
  chmod +x "$BIN/yq"
  run_logged countersign submit "$VALID"
  assert_refused 'needs yq 4 from https://github.com/mikefarah/yq'
}

@test "state file is there before the plan" {
  submit_valid
  run grep '^ln ' "$FAKE_LOG"
  assert_line --index 0 --partial /spool/state/
  assert_line --index 1 --partial /spool/pending/
}

@test "existing ID is not overwritten" {
  local id file
  submit_valid
  PATH=$BIN run_logged "$BASH" -c 'set -euo pipefail
    . "$1/lib/common.sh"; . "$1/lib/plan.sh"
    STATE=$COUNTERSIGN_STATE_DIR
    unset SRANDOM
    SRANDOM=$((16#$2))
    submit "$3"' _ "$ROOT" "$id" "$VALID"
  assert_failure 1
  assert_output --partial 'cannot store the plan'
  run bash -c 'ls "$1"/spool/*/ | wc -l' _ "$COUNTERSIGN_STATE_DIR"
  assert_output 5
}

@test "--wait 2 returns 10 after about 2 s" {
  local id file start
  submit_valid
  start=${EPOCHREALTIME/./}
  run_logged countersign status "$id" --wait 2
  assert_failure 10
  assert_equal "${#lines[@]}" 1
  assert [ "$((${EPOCHREALTIME/./} - start))" -gt 900000 ]
  assert [ "$((${EPOCHREALTIME/./} - start))" -lt 5000000 ]
}

@test "--wait returns when the state changes" {
  local id file seconds rc
  submit_valid
  for seconds in '' 0; do
    edit_state '.state = "pending"'
    rc=0
    # shellcheck disable=SC2086
    PATH=$BIN /usr/bin/timeout 20 "$BASH" "$ROOT/countersign" status "$id" --wait $seconds >"$BATS_TEST_TMPDIR/wait" &
    sleep 1.5
    edit_state '.state = "applying"'
    sleep 1.5
    kill -0 "$!"
    edit_state '.state = "done"'
    wait "$!" || rc=$?
    assert_equal "$rc" 0
    run jq -r .state "$BATS_TEST_TMPDIR/wait"
    assert_output 'done'
  done
}

@test "--wait does not miss a change in the last second" {
  local id file
  submit_valid
  rm "$BIN/sleep"
  printf '#!/bin/bash\n/usr/bin/sleep 1.1\necho "$DONE" >"$STATE_FILE"\n' >"$BIN/sleep"
  chmod +x "$BIN/sleep"
  DONE=$(jq -c '.state = "done"' "$file") STATE_FILE=$file run_logged countersign status "$id" --wait 2
  assert_success
}

@test "exit code tells the state" {
  local id file state
  submit_valid
  for state in pending:10 applying:10 failed:11 closed:12; do
    edit_state ".state = \"${state%:*}\""
    run_logged countersign status "$id"
    assert_failure "${state#*:}"
  done
  edit_state '.state = "done"'
  run_logged countersign status "$id" --wait
  assert_success
  edit_state '.state = "foo"'
  run_logged countersign status "$id"
  assert_failure 1
}

@test "ID with a slash is refused" {
  local id file bad
  submit_valid
  for bad in "../state/$id" "/$id" "${id^^}g" "$id"$'\n' '' --wait '*'; do
    run_logged countersign status "$bad"
    assert_failure 1
    assert_output 'countersign: not a plan ID'
  done
}

@test "--wait takes only a number" {
  local seconds
  for seconds in x -1 01 1.5 'a[$(touch "$OUT.x")]' ''; do
    run_logged countersign status 00000000 --wait "$seconds"
    assert_failure 1
    assert_output --partial '--wait takes seconds'
  done
}

@test "unknown ID exits 1" {
  run_logged countersign status 00000000
  assert_failure 1
  assert_output 'countersign: no such plan'
  run_logged countersign status 00000000 --wait
  assert_failure 1
}

@test "old plan is expired, exit 12" {
  local id file
  submit_valid
  edit_state '.submitted = (now - 86300 | floor | todate)'
  run_logged countersign status "$id"
  assert_failure 10
  edit_state '.submitted = (now - 86500 | floor | todate)'
  run_logged countersign status "$id"
  assert_failure 12
  assert_output --partial '"state":"closed","reason":"expired"'
  edit_state '.state = "done"'
  run_logged countersign status "$id"
  assert_success
}

@test "status without ID lists the plans of the last 7 days" {
  local id file first
  run_logged countersign status
  assert_success
  assert_output ''
  submit_valid
  edit_state '.submitted = (now - 8 * 86400 | floor | todate)'
  submit_valid
  first=$id
  edit_state '.submitted = (now - 6 * 86400 | floor | todate)'
  submit_valid
  run_logged countersign status
  assert_success
  run jq -c '[.id, .state]' <<<"$output"
  assert_output "[\"$first\",\"closed\"]"$'\n'"[\"$id\",\"pending\"]"

  # Oldest first, whatever the IDs.
  rm "${file%/*}"/*
  jq -n '{id: "00000000", state: "done", submitted: (now | floor | todate)}' >"${file%/*}/00000000.json"
  jq -n '{id: "ffffffff", state: "done", submitted: (now - 60 | floor | todate)}' >"${file%/*}/ffffffff.json"
  run_logged countersign status
  run jq -r .id <<<"$output"
  assert_output $'ffffffff\n00000000'
}

@test "status shows control characters as ?" {
  local id file
  submit_valid
  edit_state '.comment = "a\u009b\u202eb"'
  run_logged countersign status "$id"
  assert_output --partial '"comment":"a??b"'
}
