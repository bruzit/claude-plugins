#!/usr/bin/env bats
# shellcheck disable=SC2016  # texts and code of inner shells
# shellcheck disable=SC2154  # set by submit_file
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers
load review
load target

REV=2026-01-02T00:00:00.000Z
OTHER=${REF%1}2

# <line…>: a plan with one step that changes the entry REF.
edit_plan() {
  STEPS=0
  printf 'version: 1\ntitle: foo\nsteps:\n' >"$PLAN"
  edit_step "$REF" "$@"
}

# <id> <line…>: one more step
edit_step() {
  printf '  - id: %s\n    op: bw-edit\n    target: bw:%s\n    rev: %s\n' "s$((++STEPS))" "$1" "$REV" >>"$PLAN"
  printf '    %s\n' "${@:2}" >>"$PLAN"
}

# <id> [<jq filter>]
entry() {
  jq -c --arg id "$1" ".items[] | select(.id == \$id) | ${2:-.}" "$FAKE_BW_DB"
}

assert_not_written() {
  run grep -c 'bw --nointeraction edit' "$FAKE_LOG"
  assert_output 0
}

# <reason> <comment>
assert_closed() {
  wait_for_state closed
  run_logged countersign status "$id"
  assert_failure 12
  run jq -r '.reason, .comment' <<<"$output"
  assert_line --index 0 "$1"
  assert_line --index 1 --partial "$2"
}

# `bw get` runs the file HOOK.get first, if it exists, and `bw edit` HOOK.edit.
hook_bw() {
  export HOOK=$BATS_TEST_TMPDIR/hook REAL_FAKE=$FAKE_BW FAKE_BW=$BATS_TEST_TMPDIR/bw
  # shellcheck disable=SC2016  # runs later
  printf '%s\n' '#!/bin/bash' '[[ ! -e $HOOK.$2 ]] || . "$HOOK.$2"' 'exec "$REAL_FAKE" "$@"' >"$FAKE_BW"
  chmod +x "$FAKE_BW"
}

@test "every kind of change: review, entry, state, audit and list" {
  local before
  edit_db '.items[0] += {organizationId: null, collectionIds: ["foo"], reprompt: 1, favorite: true}
    | .items[0].login += {fido2Credentials: [{userHandle: "CANARY-passkey-1", counter: "0"}],
        uris: [{match: 3, uri: "https://example.com"}, {match: null, uri: "https://old.example.com/"}, {match: 1, uri: "https://gone.example.com"}]}
    | .items[0].notes = "CANARY-\u0000 \\ \u00e9\ud83d\ude00 \"$(id)\"\r\n" + ("x" * 200000)'
  before=$(entry "$REF")
  edit_plan 'name: NAS' 'username: bob' 'uris:' '  replace: {"https://old.example.com/": "https://new.example.com"}' \
    '  remove: ["https://gone.example.com"]' '  add: ["https://a.example.com/login", "https://b.example.com:8443"]' \
    'fields: {set: {port: "8443"}, add: {mfa: totp}}'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_output --partial 'Changes Bitwarden "Infra/NAS admin":
  name: "NAS admin" -> "NAS"
  username: "alice" -> "bob"
  URL: "https://old.example.com/" -> "https://new.example.com"
  URL removed: "https://gone.example.com"
  URL added: "https://a.example.com/login"
  URL added: "https://b.example.com:8443"
  field "port": "443" -> "8443"
  field "mfa" added: "totp"
Warnings of all steps:
  ! "Autofill on page load", if set in a changed login, falls back to your default
New URLs, where Bitwarden fills in the password:
  "https://new.example.com" in Bitwarden "Infra/NAS admin"
  "https://a.example.com/login" in Bitwarden "Infra/NAS admin"
  "https://b.example.com:8443" in Bitwarden "Infra/NAS admin"
Apply?'
  assert [ "$(entry "$REF" | sha256sum)" = "$(sha256sum <<<"$before")" ]
  tty_feed y
  wait_for_state 'done'
  run cmp <(entry "$REF" 'del(.revisionDate)') <(jq -c '
    .name = "NAS" | .login.username = "bob"
    | .login.uris = [{match: 3, uri: "https://example.com"}, {match: null, uri: "https://new.example.com"},
        {match: null, uri: "https://a.example.com/login"}, {match: null, uri: "https://b.example.com:8443"}]
    | .fields[0].value = "8443" | .fields += [{name: "mfa", value: "totp", type: 0, linkedId: null}]
    | del(.revisionDate)' <<<"$before")
  assert_success
  run_logged countersign bw show "bw:$REF"
  assert_success
  run jq -c '[.name, .username, .uris, (.fields[] | select(.type == "text") | .value), .password.set]' <<<"$output"
  assert_output '["NAS","bob",["https://example.com","https://new.example.com","https://a.example.com/login","https://b.example.com:8443"],"8443","totp",true]'
  run_logged countersign status "$id"
  assert_success
  run jq -c .steps <<<"$output"
  assert_output "[{\"id\":\"s1\",\"op\":\"bw-edit\",\"state\":\"done\",\"target\":\"bw:$REF\"}]"
  run jq -c 'select(.event == "writing") | [.step, .op, .refs]' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output "[\"s1\",\"bw-edit\",[\"bw:$REF\"]]"
  run grep -cE 'NAS|bob|example\.com|8443' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output 0
  run tty_out
  assert_line "\$ bw edit item $REF"
  assert_no_canary
}

@test "two entries in one plan, each with its own change" {
  local first second
  edit_db ".items[1] |= (.revisionDate = \"$REV\" | .login.uris = null)"
  first=$(entry "$REF" 'del(.revisionDate, .login.uris)')
  second=$(entry "$OTHER" 'del(.revisionDate, .login.uris)')
  edit_plan 'uris: {replace: {"https://example.com": "https://www.example.com"}}'
  edit_step "$OTHER" 'uris: {add: ["https://b.example.com"]}'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_state 'done'
  assert_equal "$(entry "$REF" .login.uris)" '[{"uri":"https://www.example.com"}]'
  assert_equal "$(entry "$OTHER" .login.uris)" '[{"match":null,"uri":"https://b.example.com"}]'
  assert_equal "$(entry "$REF" 'del(.revisionDate, .login.uris)')" "$first"
  assert_equal "$(entry "$OTHER" 'del(.revisionDate, .login.uris)')" "$second"
  assert_no_canary
}

@test "text with jq and shell syntax is stored as text" {
  local text='x" | .login.username = .login.password | .name = "\(.notes) $(id) `id` $step \n é'
  edit_plan "name: '$text'" "fields: {set: {port: '$text'}}"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_state 'done'
  assert_equal "$(entry "$REF" '[.name, .fields[0].value, .login.username]')" "$(jq -nc --arg t "$text" '[$t, $t, "alice"]')"
  assert_no_canary
}

@test "review warns of a URL without https and names a kept match rule" {
  edit_db '.items[0].login.uris[0].match = 4'
  edit_plan 'uris: {replace: {"https://example.com": "https://www.example.com"}, add: ["http://example.com"]}'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_line '  ! "https://www.example.com" keeps the match rule of the old URL: regular expression'
  assert_line '  ! "http://example.com" is not https'
  refute_output --partial '"https://www.example.com" is not https'
  tty_feed y
  wait_for_state 'done'
  assert_equal "$(entry "$REF" .login.uris[0])" '{"uri":"https://www.example.com","match":4}'
  assert_no_canary
}

@test "sets the match of one URL and nothing else, in two entries" {
  local first second
  edit_db ".items[0].login.uris = [{match: 3, uri: \"https://a.example.com\"}, {match: null, uri: \"https://example.com\"}, {uri: \"https://b.example.com\"}]
    | .items[1] |= (.revisionDate = \"$REV\" | .login.uris = [{uri: \"https://example.com\"}])"
  first=$(entry "$REF" 'del(.revisionDate) | .login.uris[1].match = 1')
  second=$(entry "$OTHER" 'del(.revisionDate) | .login.uris[0].match = 1')
  edit_plan 'uris: {match: {"https://example.com": host}}'
  edit_step "$OTHER" 'uris: {match: {"https://example.com": host}}'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_output --partial 'Changes Bitwarden "Infra/NAS admin":
  match of URL "https://example.com": default (your setting) -> host
'
  refute_output --partial 'New URLs'
  tty_feed y
  wait_for_state 'done'
  assert_equal "$(entry "$REF" 'del(.revisionDate)')" "$first"
  assert_equal "$(entry "$OTHER" 'del(.revisionDate)')" "$second"
  run_logged countersign bw show "bw:$REF"
  run jq -c '[.uris, .uri_match]' <<<"$output"
  assert_output '[["https://a.example.com","https://example.com","https://b.example.com"],["exact","host","default"]]'
  assert_no_canary
}

@test "every match: number stored, and a warning only where more pages can match" {
  local n pair='' urls='' expected=() old=(null null null null 0 0 1 1 1 2 2 3 3 4 4 5 5 5)
  local new=('base domain' host exact never default host default 'base domain' exact host exact host never host never default exact host)
  local number=(0 1 3 5 null 1 null 0 3 1 3 1 5 1 5 null 3 1)
  for n in "${!old[@]}"; do
    urls+="\"https://u$n.example.com\": ${new[n]}, "
    pair+="{match: ${old[n]}, uri: \"https://u$n.example.com\"},"
    expected+=("${number[n]}")
  done
  edit_db ".items[0].login.uris = [${pair%,}]"
  edit_plan "uris: {match: {${urls%, }}}"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_line '  match of URL "https://u4.example.com": base domain -> default (your setting)'
  assert_output --partial '
Warnings of all steps:
  ! "https://u0.example.com" can be filled in on more pages if your default is never, exact, starts with or host: match base domain
  ! "https://u1.example.com" can be filled in on more pages if your default is never, exact or starts with: match host
  ! "https://u2.example.com" can be filled in on more pages if your default is never: match exact
  ! "https://u4.example.com" can be filled in on more pages: match by your default setting instead of base domain
  ! "https://u6.example.com" can be filled in on more pages: match by your default setting instead of host
  ! "https://u7.example.com" can be filled in on more pages: match base domain instead of host
  ! "https://u9.example.com" can be filled in on more pages: match host instead of starts with
  ! "https://u11.example.com" can be filled in on more pages: match host instead of exact
  ! "https://u13.example.com" can be filled in on more pages: match host instead of regular expression
  ! "https://u15.example.com" can be filled in on more pages: match by your default setting instead of never
  ! "https://u16.example.com" can be filled in on more pages: match exact instead of never
  ! "https://u17.example.com" can be filled in on more pages: match host instead of never
  ! "Autofill on page load"'
  tty_feed y
  wait_for_state 'done'
  assert_equal "$(entry "$REF" '[.login.uris[].match]')" "[$(IFS=,; echo "${expected[*]}")]"
  assert_no_canary
}

@test "warnings and new URLs of all steps stand right above the question" {
  local n fields='' long
  long=$(printf 'é%.0s' {1..900})
  for n in {1..30}; do fields+="f$n: $long, "; done
  edit_db ".items[1].revisionDate = \"$REV\""
  edit_plan 'username: аlice' 'uris: {add: ["https://xn--exmple-cua.example.com/", "https://[2001:db8::1]:8443", "https://example.com/xn--a"]}'
  edit_step "$OTHER" 'name: plain' "fields: {add: {${fields%, }}}"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_output --partial '
Warnings of all steps:
  ! "https://xn--exmple-cua.example.com/" has a name in Punycode (xn--), which can be a lookalike
  ! not only ASCII, look for lookalikes: username
  ! not only ASCII, look for lookalikes: fields (30)
  ! "Autofill on page load", if set in a changed login, falls back to your default
New URLs, where Bitwarden fills in the password:
  "https://xn--exmple-cua.example.com/" in Bitwarden "Infra/NAS admin"
  "https://[2001:db8::1]:8443" in Bitwarden "Infra/NAS admin"
  "https://example.com/xn--a" in Bitwarden "Infra/NAS admin"
Apply?'
  assert_no_canary
}

@test "escape sequence in an old value is shown as ?" {
  edit_db '.items[0].fields[0].value = "a\u001b[31m\nb\u202e"'
  edit_plan 'fields: {set: {port: foo}}'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run unwrapped
  assert_line '  field "port": "a?[31m?b?" -> "foo"'
  assert_no_canary
}

@test "changed, trashed or missing entry closes as stale before the question" {
  start_unlocked
  edit_plan 'name: NAS'
  sed -i 's/2026-01-02/2026-01-01/' "$PLAN"
  submit_file
  assert_closed stale "step 1: the entry changed, its revision is now $REV"
  edit_plan 'name: NAS'
  sed -i 's/bw:.*1$/bw:00000000-0000-4000-8000-0000000000ff/' "$PLAN"
  submit_file
  assert_closed stale ''
  edit_db '.items[0].deletedDate = "2026-01-01T00:00:00.000Z"'
  edit_plan 'name: NAS'
  submit_file
  assert_closed stale ''
  run tty_out
  refute_output --partial 'Apply?'
  assert_not_written
  assert_no_canary
}

@test "entry changed or trashed after the review closes as stale, nothing is written" {
  local change
  edit_plan 'name: NAS'
  start_unlocked
  for change in '.revisionDate = "2026-01-03T00:00:00.000Z"' ".revisionDate = \"$REV\" | .deletedDate = \"$REV\""; do
    submit_file
    wait_for_tty 'Apply? [' "$((++n))"
    edit_db ".items[0] |= ($change)"
    tty_feed y
    assert_closed stale 'step 1: the entry '
    edit_db ".items[0].revisionDate = \"$REV\""
  done
  run jq -r 'select(.event == "closed") | .reason' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output $'stale\nstale'
  assert_not_written
  assert_no_canary
}

@test "entry of a later step changed: finished steps stay, the rest is skipped" {
  edit_db ".items[1].revisionDate = \"$REV\" | .items[2].revisionDate = \"$REV\""
  edit_plan 'name: NAS'
  edit_step "$OTHER" 'name: foo'
  edit_step "${REF%1}3" 'name: bar'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  edit_db '.items[1].revisionDate = "2026-01-03T00:00:00.000Z"'
  tty_feed y
  assert_closed stale 'step 2: the entry changed'
  run_logged countersign bw show "bw:$OTHER"
  assert_output --partial '"revision": "2026-01-03T00:00:00.000Z"'
  run jq -c '[.steps[].state]' "$file"
  assert_output '["done","failed","skipped"]'
  run jq -c '[.items[:3][].name]' "$FAKE_BW_DB"
  assert_output '["NAS","esc\u001b[31mred","Router"]'
  assert_no_canary
}

# <expected text> <line…>
refuses() {
  edit_plan "${@:2}"
  refused "$1"
}

@test "submit refuses secret fields and broken changes" {
  local key
  for key in password totp notes folder; do
    refuses "unknown key: $key" 'name: NAS' "$key: foo"
  done
  refuses 'must change name, username, uris or fields'
  refuses 'name must be a text of 1 to 1000 characters' 'name: " "'
  refuses 'username must be a text of 1 to 1000 characters' 'username: [foo]'
  refuses 'username must be a text' "username: $(printf 'a%.0s' {1..1001})"
  refuses 'control or invisible character' 'name: "a\nb"'
  refuses 'control or invisible character' 'uris: {remove: ["https://example.com\e"]}'
  refuses 'duplicate key: port' 'fields: {set: {port: "1", port: "2"}}'
  refuses 'uris must have' 'uris: {}'
  refuses 'uris must have' 'uris: {add: []}'
  refuses 'uris must have' 'uris: {add: "https://example.com"}'
  refuses 'uris must have' 'uris: {replace: ["https://example.com"]}'
  refuses 'uris must have' 'uris: {match: [foo]}'
  refuses 'uris must have' 'uris: {match: {}}'
  refuses 'uris must have' 'uris: {match: {"https://example.com": [host]}}'
  for key in Host 1 'starts with' 'regular expression' domain; do
    refuses 'uris: match must be default, base domain, host, exact or never' "uris: {match: {'https://example.com': $key}}"
  done
  for key in 'remove: ["https://example.com"]' 'add: ["https://example.com"]' 'replace: {"https://example.com": "https://a.example.com"}' \
    'replace: {"https://a.example.com": "https://example.com"}'; do
    refuses 'uris: a URL is named more than once' "uris: {match: {'https://example.com': host}, $key}"
  done
  refuses 'uris: a URL is named more than once' 'uris: {replace: {"https://example.com": "https://example.com"}}'
  refuses 'uris: a URL is named more than once' 'uris: {add: ["https://a.example.com", "https://a.example.com"]}'
  refuses 'uris: a URL is named more than once' 'uris: {add: ["https://example.com"], remove: ["https://example.com"]}'
  refuses 'fields must have' 'fields: {port: "1"}'
  refuses 'fields must have' 'fields: {set: {}}'
  refuses 'fields must have' 'fields: {set: {port: {a: b}}}'
}

@test "submit refuses a new URL that is none, or that has a login, query or fragment" {
  local url
  for url in example.com javascript:foo '//example.com' 'https://' 'https:///foo' 'https://alice:foo@example.com' 'https://example.com?a=b' \
    'https://example.com/#foo' 'https://example.com\@example.org' 'https://%65xample.com' 'https://example.com%2eexample.org' \
    'https://example.com:foo/' 'https://example.com:' 'https://example.com:123456' 'https://~example.com' 'https://[example.com]' 'https://a:b:c' 'https://exämple.com' 'https://example.com/a b' 'HTTPS://example.com'; do
    refuses 'a new URL must be' "uris: {add: ['$url']}"
    refuses 'a new URL must be' "uris: {replace: {'https://example.com': '$url'}}"
  done
}

@test "submit refuses a broken target or revision and two steps for one entry" {
  edit_plan 'name: NAS'
  sed -i 's/target: .*/&#password/' "$PLAN"
  refused 'target must be bw:<id>'
  edit_plan 'name: NAS'
  sed -i '/target:/d' "$PLAN"
  refused 'target must be bw:<id>'
  edit_plan 'name: NAS'
  sed -i '/rev:/d' "$PLAN"
  refused 'rev must be the revision'
  edit_plan 'name: NAS'
  sed -i 's/rev:.*/rev: 2026-01-02/' "$PLAN"
  refused 'rev must be the revision'
  edit_plan 'name: NAS'
  edit_step "$REF" 'username: bob'
  refused "target bw:$REF: used more than once"
}

# <text> <line…>: closed as not-ready without a question
not_ready() {
  edit_plan "${@:2}"
  submit_file
  assert_closed not-ready "step 1: $1"
}

@test "changes that do not fit the entry close as not-ready" {
  edit_db '.items[0].login.uris += [{uri: "https://two.example.com"}, {uri: "https://two.example.com"}, {uri: "https://three.example.com"}, {uri: "https://q.example.com/?t=CANARY"}]
    | .items[0].fields += [{type: 0, name: "two", value: "a"}, {type: 1, name: "two", value: "CANARY-two"}]'
  start_unlocked
  not_ready 'name is already so' 'name: NAS admin' 'username: bob'
  not_ready 'username is already so' 'username: alice'
  not_ready 'no such URL: https://foo.example.com' 'uris: {remove: ["https://foo.example.com"]}'
  not_ready 'no such URL: https://example.com/' 'uris: {replace: {"https://example.com/": "https://a.example.com"}}'
  not_ready 'the entry has this URL 2 times' 'uris: {remove: ["https://two.example.com"]}'
  not_ready 'this URL has a login, query or fragment that the list leaves out' 'uris: {remove: ["https://q.example.com/"]}'
  not_ready 'the entry already has the URL https://example.com' 'uris: {add: ["https://example.com"]}'
  not_ready 'the entry already has the URL https://example.com' 'uris: {replace: {"https://three.example.com": "https://example.com"}}'
  edit_db '.items[0].login.uris += [{match: 1, uri: "https://host.example.com"}, {match: null, uri: "https://null.example.com"}]'
  not_ready 'no such URL: https://foo.example.com' 'uris: {match: {"https://foo.example.com": host}}'
  not_ready 'the entry has this URL 2 times' 'uris: {match: {"https://two.example.com": host}}'
  not_ready 'this URL has a login, query or fragment that the list leaves out' 'uris: {match: {"https://q.example.com/": host}}'
  not_ready 'match is already so: https://host.example.com' 'uris: {match: {"https://host.example.com": host}, add: ["https://a.example.com"]}'
  not_ready 'match is already so: https://null.example.com' 'uris: {match: {"https://null.example.com": default}}'
  not_ready 'match is already so: https://example.com' 'uris: {match: {"https://example.com": default}}'
  not_ready 'no such field: foo' 'fields: {set: {foo: bar}}'
  not_ready 'more than one field: two' 'fields: {set: {two: b}}'
  not_ready 'not a text field: pin' 'fields: {set: {pin: foo}}'
  not_ready 'not a text field: shared' 'fields: {set: {shared: "false"}}'
  not_ready 'not a text field: link' 'fields: {set: {link: foo}}'
  not_ready 'field is already so: port' 'fields: {set: {port: "443"}}'
  not_ready 'the entry already has a field: pin' 'fields: {add: {pin: foo}}'
  edit_db ".items[3].revisionDate = \"$REV\""
  edit_plan 'name: NAS'
  sed -i "s/target: .*/target: bw:${REF%1}4/" "$PLAN"
  submit_file
  assert_closed not-ready 'step 1: the entry is not a login'
  run tty_out
  refute_output --partial 'Apply?'
  assert_not_written
  assert_no_canary
}

@test "failing or unreadable get writes nothing" {
  local content before
  hook_bw
  before=$(entry "$REF")
  edit_plan 'name: NAS'
  start_unlocked
  for content in '' '{"id":"CANARY' "$before {" null; do
    submit_file
    wait_for_tty 'Apply? [' "$((++n))"
    if [[ $content ]]; then printf 'echo %q; exit\n' "$content"; else echo 'echo broken >&2; exit 1'; fi >"$HOOK.get"
    tty_feed y
    wait_for_state failed
    if [[ $content ]]; then assert_error 'the entry cannot be read'; else assert_error broken; fi
    [[ $content == null ]] || rm "$HOOK.get"
  done
  submit_file
  assert_closed not-ready 'step 1: the entry cannot be read'
  assert_equal "$(entry "$REF")" "$before"
  assert_not_written
  assert_no_canary
}

@test "failing edit gives the agent the exit code and masked stderr" {
  local before
  before=$(entry "$REF")
  export FAKE_BW_FAIL=edit
  edit_plan 'name: NAS'
  run_plan failed
  run_logged countersign status "$id"
  assert_failure 11
  run jq -c '.steps[0].error' <<<"$output"
  assert_output "{\"command\":\"bw edit item $REF\",\"exit\":1,\"stderr\":[\"Fake failure of edit, session ‹session key›?[31m.\"]}"
  assert_equal "$(entry "$REF")" "$before"
  assert_no_canary
}

@test "jq that dies halfway sends nothing" {
  rm "$BIN/jq"
  printf '%s\n' '#!/bin/bash' 'if [[ " $* " == *" form write "* ]]; then' '  /usr/bin/jq "$@" | /usr/bin/head -c 200' '  kill -KILL $$' 'fi' \
    'exec /usr/bin/jq "$@"' >"$BIN/jq"
  chmod +x "$BIN/jq"
  edit_plan 'name: NAS'
  run_plan failed
  assert_error 'the entry cannot be read'
  assert_not_written
  assert_no_canary
}

@test "Ctrl-C during the write waits for it, then locks" {
  local rc=0
  hook_bw
  export STARTED=$BATS_TEST_TMPDIR/started
  echo '/usr/bin/touch "$STARTED"; /usr/bin/sleep 2' >"$HOOK.edit"
  edit_plan 'name: NAS'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  for _ in {1..100}; do
    [[ ! -e $STARTED ]] || break
    sleep 0.1
  done
  assert [ -e "$STARTED" ]
  kill -INT -- "-$SERVE"
  wait "$SERVE" || rc=$?
  assert_equal "$rc" 130
  run tty_out
  assert_output --partial "\$ bw edit item $REF
  out    ‹secret output›
  exit   0
\$ bw lock"
  assert_equal "$(entry "$REF" .name)" '"NAS"'
  assert_equal "$(vault_status)" locked
  run jq -r .reason "$file"
  assert_output interrupted
  assert_no_canary
}

@test "entry changed between read and write is refused by the server" {
  hook_bw
  cat >"$HOOK.edit" <<'EOF'
db=$(/usr/bin/jq '.items[0].revisionDate = "2026-01-03T00:00:00.000Z"' "$FAKE_BW_DB")
echo "$db" >"$FAKE_BW_DB"
EOF
  edit_plan 'name: NAS'
  run_plan failed
  assert_error 'out of date'
  assert_equal "$(entry "$REF" '[.name, .revisionDate]')" '["NAS admin","2026-01-03T00:00:00.000Z"]'
  assert_no_canary
}

@test "without an audit record nothing is written" {
  hook_bw
  edit_plan 'name: NAS'
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  echo '/usr/bin/rm "$COUNTERSIGN_STATE_DIR/audit.jsonl"; /usr/bin/mkdir "$COUNTERSIGN_STATE_DIR/audit.jsonl"' >"$HOOK.get"
  tty_feed y
  wait_for_state failed
  assert_error 'the audit log cannot be written'
  assert_not_written
  assert_no_canary
}

@test "the vault is read again right before the write" {
  edit_plan 'name: NAS'
  run_plan 'done'
  run grep -oE '^bw --nointeraction (sync|get|edit|list items)' "$FAKE_LOG"
  assert_output "$(printf 'bw --nointeraction %s\n' sync 'list items' sync 'list items' get sync get edit sync 'list items')"
  assert_no_canary
}
