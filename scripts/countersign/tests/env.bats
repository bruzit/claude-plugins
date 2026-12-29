#!/usr/bin/env bats
# shellcheck disable=SC2016  # texts and code of inner shells
# shellcheck disable=SC2154  # set by submit_file
# shellcheck disable=SC2030,SC2031  # each test is a subshell on purpose

load helpers
load review

PASSWORD="{from: 'bw:$REF#password'}"

# A repository that ignores .env files, and a config that allows them there.
project() {
  DIR=$HOME/example TARGET=$HOME/example/.env.plan
  mkdir "$DIR"
  git init -q "$DIR"
  printf '.env*\n' >"$DIR/.gitignore"
  allow "$HOME/*/.env*"
}

allow() {
  printf 'env-write:\n  paths:\n' >"$COUNTERSIGN_CONFIG_DIR/config.yaml"
  printf '    - "%s"\n' "$@" >>"$COUNTERSIGN_CONFIG_DIR/config.yaml"
}

# <line of values…>: a plan that writes TARGET.
env_plan() {
  printf 'version: 1\ntitle: foo\nsteps:\n  - id: env\n    op: env-write\n    path: "%s"\n    values:\n' "$TARGET" >"$PLAN"
  printf '      %s\n' "$@" >>"$PLAN"
}

submit_env() {
  env_plan "$@"
  submit_file
}

# Submits the plan, approves it and waits for <state>.
run_env() {
  local asked
  asked=$(grep -aoF 'Apply? [' "$COUNTERSIGN_TTY_OUT" | wc -l)
  submit_env "${@:2}"
  [[ ${SERVE:-} ]] || start_unlocked
  wait_for_tty 'Apply? [' "$((asked + 1))"
  tty_feed y
  wait_for_state "$1"
}

# <text>: `submit` refuses the plan.
refused() {
  run_logged countersign submit "$PLAN"
  assert_failure 1
  assert_output --partial "$1"
  assert [ ! -e "$COUNTERSIGN_STATE_DIR/spool/pending" ] || [ ! "$(ls "$COUNTERSIGN_STATE_DIR/spool/pending")" ]
}

# <text>: what the agent learns about the failed step.
assert_error() {
  run_logged countersign status "$id"
  assert_failure 11
  run jq -r '.steps[-1].error.stderr[]' <<<"$output"
  assert_output --partial "$1"
}

# <text>: `serve` closed the plan without a question.
assert_not_ready() {
  wait_for_state closed
  run_logged countersign status "$id"
  assert_failure 12
  run jq -r '.reason, .comment' <<<"$output"
  assert_line --index 0 not-ready
  assert_line --index 1 --partial "$1"
}

# What the terminal shows, with the lines that were cut to its width put together.
unwrapped() {
  tty_out | sed -z 's/\n    //g'
}

# No temporary file is left.
assert_files() {
  run ls -A "$DIR"
  assert_output "$(printf '%s\n' "$@")"
}

@test "writes a new file: review, mode, state and audit" {
  project
  submit_env "PASSWORD: $PASSWORD" 'APP_ID: {literal: "0123"}'
  start_unlocked
  wait_for_tty 'Apply?'
  assert [ ! -e "$TARGET" ]
  run unwrapped
  assert_line "Writes \"$TARGET\", a new file:"
  assert_line 'The agent learns only path and names, but all that runs as you can read a file.'
  run grep -a '^  [A-Z]' "$COUNTERSIGN_TTY_OUT"
  assert_output - <<'EOF'
  PASSWORD: the password of Bitwarden "Infra/NAS admin"
  APP_ID: the text "0123", from the session
EOF
  tty_feed y
  wait_for_state 'done'
  run cat "$TARGET"
  assert_output $'PASSWORD=CANARY-password-1\nAPP_ID=0123'
  run stat -c %a "$TARGET"
  assert_output 600
  run_logged countersign status "$id"
  assert_success
  run jq -c .steps <<<"$output"
  assert_output "[{\"id\":\"env\",\"op\":\"env-write\",\"state\":\"done\",\"path\":\"$TARGET\",\"keys\":[\"PASSWORD\",\"APP_ID\"]}]"
  run jq -c 'select(.event == "writing") | [.step, .op, .refs, .path]' "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output "[\"env\",\"env-write\",[\"bw:$REF#password\"],\"$TARGET\"]"
  run grep -c 0123 "$COUNTERSIGN_STATE_DIR/audit.jsonl"
  assert_output 0
  assert_files .env.plan .git .gitignore
  assert_no_canary "$TARGET"
}

@test "replaces in place, adds at the end and keeps every other byte" {
  project
  printf '# CANARY it'\''s\r\n\n  export  PASSWORD="old \\" x" # y\nA=1\r\nB='\''two words'\''  # c\n' >"$TARGET"
  printf '# \xff\xe9\nPASSWORDS=x\nLAST=x' >>"$TARGET"
  chmod 640 "$TARGET"
  submit_env "NEW: {literal: a b}" "PASSWORD: $PASSWORD"
  start_unlocked
  wait_for_tty 'Apply?'
  run tty_out
  refute_output --partial 'two words'
  run unwrapped
  assert_line "Writes \"$TARGET\": lines replaced 1, added 1, kept 7"
  assert_line '  NEW: the text "a b", from the session'
  assert_line '  PASSWORD (replaced): the password of Bitwarden "Infra/NAS admin"'
  assert_line 'What the replaced lines hold now is lost for good.'
  tty_feed y
  wait_for_state 'done'
  printf '# CANARY it'\''s\r\n\n  export  PASSWORD=CANARY-password-1\nA=1\r\nB='\''two words'\''  # c\n# \xff\xe9\nPASSWORDS=x\nLAST=x\nNEW='\''a b'\''\n' \
    >"$BATS_TEST_TMPDIR/expected"
  run cmp "$BATS_TEST_TMPDIR/expected" "$TARGET"
  assert_success
  run stat -c %a "$TARGET"
  assert_output 600
  assert_no_canary "$TARGET"
}

@test "missing final line break stays missing when nothing is added" {
  project
  printf 'PASSWORD=old\nLAST=x' >"$TARGET"
  run_env 'done' "PASSWORD: $PASSWORD"
  run cmp <(printf 'PASSWORD=CANARY-password-1\nLAST=x') "$TARGET"
  assert_success
  assert_no_canary "$TARGET"
}

# Bash and direnv must give back each value that gets a line.
check_quotes() {
  # shellcheck disable=SC1003  # backslashes
  local value n=0 values=(
    foo a=b '=a' '' 'a b' ' a ' '#a' 'a#b' 'a #b' '$HOME' '${HOME}' '$(id)' 'a$' '`id`' 'a\b' 'a\nb' 'a\' '\' '"' '"a"' 'a"b'
    '~' 'a:~/b' '~root' '!!' 'a!b' '{a,b}' '*' '[a]' 'a;b' 'a&b' 'a|b' '<a' '(a)' '-n' 'é漢' $'a\xc2\xa0b' $'\xe2\x80\x8b' '%s' '&' '\&'
    "'" "it's" "'a'" "a'b\"c" "a'\\b" "a'\\" "a'\\\\" "a'\`id\`" "a' #b" "a'&\\&" "a'!!" "a'é漢" "'\"\\\`"
    'QBx0!%^&*@#$abc' 'aGVsbG8/d29ybGQ+Zm9v=='
  )
  PATH=$BIN "$BASH" -c '. "$1/lib/steps/env-write.sh"
    n=0
    for VALUE in "${@:2}"; do env_quote || exit 1; printf "V%s=%s\n" "$((n++))" "$QUOTE"; done' _ "$ROOT" "${values[@]}" \
    >"$BATS_TEST_TMPDIR/all.env"
  # shellcheck disable=SC1090
  . <("$@" "$BATS_TEST_TMPDIR/all.env")
  for value in "${values[@]}"; do
    local name=V$n
    n=$((n + 1))
    [[ ${!name-unset} == "$value" ]] || fail "$name is [${!name-unset}], not [$value]: $(grep -a "^$name=" "$BATS_TEST_TMPDIR/all.env")"
  done
  assert [ "$n" -gt 50 ]
}

@test "Bash reads every written form as the value" {
  check_quotes cat
  LC_ALL=C check_quotes cat
}

@test "direnv reads every written form as the value" {
  local direnv
  direnv=$(type -P direnv) || skip 'needs direnv'
  check_quotes "$direnv" dotenv bash
}

@test "value that Bash and direnv read differently has no form" {
  local value
  for value in "'\$" "a'\\nb" "a'\\r"; do
    VALUE=$value run "$BASH" -c 'v=$VALUE; . "$1/lib/steps/env-write.sh"; VALUE=$v; env_quote' _ "$ROOT"
    assert_failure 1
  done
}

@test "value without a form, with a line break or a control character fails and leaves the file alone" {
  local value
  project
  printf 'PASSWORD=old\n' >"$TARGET"
  chmod 644 "$TARGET"
  touch -d 2026-01-01 "$TARGET"
  for value in "CANARY'\$" 'CANARY\n' 'CANARY\t1' 'CANARY\u0000'; do
    edit_db ".items[0].login.password = \"${value}\""
    run_env failed "ID: {literal: a}" "PASSWORD: $PASSWORD"
    if [[ $value == *\'* ]]; then assert_error 'no common form'; else assert_error 'has a line break or another control character'; fi
    run cat "$TARGET"
    assert_output 'PASSWORD=old'
    run stat -c '%a %y' "$TARGET"
    assert_output --regexp '^644 2026-01-01'
  done
  assert_files .env.plan .git .gitignore
  assert_no_canary
}

@test "value is written exactly, not as it is displayed" {
  project
  edit_db '.items[0].login.password = " CANARY é漢\u200b\u202e \"\\ "'
  run_env 'done' "PASSWORD: $PASSWORD"
  # shellcheck disable=SC1090
  . "$TARGET"
  assert_equal "$PASSWORD" $' CANARY é漢\xe2\x80\x8b\xe2\x80\xae "\\ '
  assert_no_canary "$TARGET"
}

@test "failing get of the last value leaves the file alone" {
  project
  printf 'PIN=old\n' >"$TARGET"
  submit_env "PASSWORD: $PASSWORD" "PIN: {from: 'bw:$REF#field:pin'}"
  start_unlocked
  wait_for_tty 'Apply?'
  edit_db '.items[0].fields = []'
  tty_feed y
  wait_for_state failed
  assert_error 'PIN: no readable value'
  run cat "$TARGET"
  assert_output 'PIN=old'
  assert_files .env.plan .git .gitignore
  assert_no_canary
}

@test "failing bw gives the agent the exit code and masked stderr" {
  project
  export FAKE_BW_FAIL=get
  run_env failed "PASSWORD: $PASSWORD"
  assert_error 'Fake failure of get, session ‹session key›'
  run jq -c '.steps[0].error | [.command, .exit]' "$file"
  assert_output "[\"bw get item $REF\",1]"
  assert [ ! -e "$TARGET" ]
  assert_no_canary
}

@test "literals are shown quoted and read as text" {
  project
  submit_env 'A: {literal: ~}' 'B: {literal: }' $'C:\n        literal: abc #def' 'D: {literal: "a\"\\b "}' 'E: {literal: 010}'
  start_unlocked
  wait_for_tty 'Apply?'
  run grep -a '^  [A-Z]:' "$COUNTERSIGN_TTY_OUT"
  assert_output - <<'EOF'
  A: the text "~", from the session
  B: the text "", from the session
  C: the text "abc", from the session
  D: the text "a\"\\b ", from the session
  E: the text "010", from the session
EOF
  tty_feed y
  wait_for_state 'done'
  run cat "$TARGET"
  assert_output $'A=\'~\'\nB=\nC=abc\nD=\'a"\\b \'\nE=010'
  assert_no_canary
}

@test "target changed after the review fails the step" {
  project
  submit_env "PASSWORD: $PASSWORD"
  start_unlocked
  wait_for_tty 'Apply?'
  printf 'A=1\n' >"$TARGET"
  tty_feed y
  wait_for_state failed
  assert_error 'the target changed after the review'
  submit_env "PASSWORD: $PASSWORD"
  wait_for_tty 'Apply?' 2
  printf '\n' >>"$TARGET"
  tty_feed y
  wait_for_state failed
  assert_error 'the target changed after the review'
  submit_env "PASSWORD: $PASSWORD"
  wait_for_tty 'Apply?' 3
  rm "$TARGET"
  tty_feed y
  wait_for_state failed
  assert_error 'the target changed after the review'
  assert_files .git .gitignore
  assert_no_canary
}

@test "path swapped after the review fails the step" {
  project
  mkdir "$HOME/other"
  submit_env "PASSWORD: $PASSWORD"
  start_unlocked
  wait_for_tty 'Apply?'
  mv "$DIR" "$DIR.moved"
  ln -s "$HOME/other" "$DIR"
  tty_feed y
  wait_for_state failed
  assert_error 'symbolic link'
  rm "$DIR"
  mv "$DIR.moved" "$DIR"
  submit_env "PASSWORD: $PASSWORD"
  wait_for_tty 'Apply?' 2
  ln -s "$HOME/other/.env" "$TARGET"
  tty_feed y
  wait_for_state failed
  assert_error 'not a regular file'
  rm "$TARGET"
  submit_env "PASSWORD: $PASSWORD"
  wait_for_tty 'Apply?' 3
  : >"$DIR/.gitignore"
  tty_feed y
  wait_for_state failed
  assert_error 'does not ignore it'
  run ls -A "$HOME/other"
  assert_output ''
  assert_files .git .gitignore
  assert_no_canary
}

@test "directory swapped during the write does not redirect it" {
  project
  mkdir "$HOME/other"
  # The swap happens after every check of the path.
  rm "$BIN/mktemp"
  printf '#!/bin/bash\n[[ $1 == -d ]] || { mv "%s" "%s.moved"; ln -s "%s" "%s"; }\nexec /usr/bin/mktemp "$@"\n' \
    "$DIR" "$DIR" "$HOME/other" "$DIR" >"$BIN/mktemp"
  chmod +x "$BIN/mktemp"
  submit_env "PASSWORD: $PASSWORD"
  start_unlocked
  wait_for_tty 'Apply?'
  tty_feed y
  wait_for_state 'done'
  run ls -A "$HOME/other"
  assert_output ''
  assert_no_canary "$DIR.moved/.env.plan"
}

@test "path rules at submit" {
  local path
  project
  mkdir -p "$DIR/sub" "$DIR/.env.dir" "$HOME/tracked"
  ln -s "$DIR" "$HOME/link"
  ln -s missing "$DIR/.env.link"
  mkfifo "$DIR/.env.fifo"
  for path in .env ./.env '~'/.env "$DIR/../example/.env" "$DIR/./.env" "$DIR//.env" "$DIR/.env/" "$DIR/.." / "$DIR/.env*" "$DIR/.env[a]"; do
    TARGET=$path env_plan 'A: {literal: a}'
    refused 'step 1: path must be absolute'
  done
  for path in "$DIR/sub/.env" "$DIR/env" "$HOME/.env" /etc/.env; do
    TARGET=$path env_plan 'A: {literal: a}'
    refused "$path: $COUNTERSIGN_CONFIG_DIR/config.yaml does not allow this path"
    assert_output --partial "env-write: {paths: [\"$path\"]}"
  done
  for path in "$HOME/link/.env" "$HOME/missing/.env"; do
    TARGET=$path env_plan 'A: {literal: a}'
    refused 'the directory is missing or its path has a symbolic link'
  done
  for path in .env.link .env.dir .env.fifo; do
    TARGET=$DIR/$path env_plan 'A: {literal: a}'
    refused 'the target is not a regular file'
  done
  assert_no_canary
}

@test "values are checked at submit" {
  local values
  project
  for values in 'A-B: {literal: a}' '1A: {literal: a}' '"A=B": {literal: a}' '"": {literal: a}' 'é: {literal: a}'; do
    env_plan "$values"
    refused 'not a name for a variable'
  done
  for values in 'A: foo' 'A: {}' 'A: [a]' 'A: {from: a, literal: a}' 'A: {literal: a, foo: a}'; do
    env_plan "$values"
    refused 'step 1: A: must have either from or literal'
  done
  env_plan 'A: {literal: [a]}'
  refused 'A: literal must be a text'
  env_plan "A: {from: 'bw:$REF#username'}"
  refused 'A: from must be'
  env_plan 'A: {literal: "a\nb"}'
  refused 'control or invisible character'
  env_plan 'A: {literal: a}' 'A: {literal: b}'
  refused 'duplicate key: A'
  env_plan 'A: {literal: a}'
  sed -i 's/op:/from: foo\n    op:/' "$PLAN"
  refused 'unknown key: from'
  sed -i '/values:/,$d' "$PLAN"
  refused 'values must be a mapping'
  env_plan 'A: {literal: a}'
  sed 's/id: env/id: b/; 1,/^steps/d' "$PLAN" >"$BATS_TEST_TMPDIR/step"
  cat "$BATS_TEST_TMPDIR/step" >>"$PLAN"
  refused "path $TARGET: used more than once"
}

@test "without a config every write is refused, also by serve" {
  project
  submit_env "PASSWORD: $PASSWORD"
  rm "$COUNTERSIGN_CONFIG_DIR/config.yaml"
  start_unlocked
  assert_not_ready 'step 1: '"$COUNTERSIGN_CONFIG_DIR"'/config.yaml does not allow this path'
  refused "env-write: {paths: [\"$TARGET\"]}"
  run tty_out
  refute_output --partial 'Apply?'
  allow "$HOME/*/.env*"
  submit_env "PASSWORD: $PASSWORD"
  wait_for_tty 'Apply?'
  assert_no_canary
}

@test "config is read strictly" {
  local text
  project
  env_plan 'A: {literal: a}'
  while IFS= read -r text; do
    printf '%b' "$text" >"$COUNTERSIGN_CONFIG_DIR/config.yaml"
    refused 'the config'
  done <<'EOF'

foo
{}
foo: bar
env-write: {paths: [/a]}\nfoo: bar
env-write: [a]
env-write: {paths: [/a], foo: bar}
env-write: {paths: /a}
env-write: {paths: [a]}
env-write: {paths: ["~/a"]}
env-write: {paths: [{a: b}]}
env-write: {paths: ["/a\\nb"]}
env-write: &a {paths: [/a]}
env-write: {paths: [/a]}\nenv-write: {paths: [/b]}
env-write: {paths: [
EOF
  rm "$COUNTERSIGN_CONFIG_DIR/config.yaml"
  mkdir "$COUNTERSIGN_CONFIG_DIR/config.yaml"
  refused 'the config cannot be read'
  rmdir "$COUNTERSIGN_CONFIG_DIR/config.yaml"
  allow /a '/b/*' "$TARGET"
  submit_file
}

@test "broken config closes the plan and does not end serve" {
  project
  submit_env 'A: {literal: a}'
  echo 'a: [' >"$COUNTERSIGN_CONFIG_DIR/config.yaml"
  start_unlocked
  assert_not_ready 'the config is not readable as YAML'
  allow "$HOME/*/.env*"
  submit_env 'A: {literal: a}'
  wait_for_tty 'Apply?'
}

@test "target tracked by Git or not ignored is refused, outside a repository it is allowed" {
  local GIT_DIR
  project
  TARGET=$DIR/.env.tracked
  touch "$TARGET"
  git -C "$DIR" add -f "$TARGET"
  env_plan 'A: {literal: a}'
  refused 'Git tracks the target or does not ignore it'
  # Deleted, but still in the index.
  rm "$TARGET"
  refused 'Git tracks the target or does not ignore it'
  # Git variables of the caller do not change the answer.
  git init -q "$HOME/other"
  export GIT_DIR=$HOME/other/.git GIT_WORK_TREE=$DIR GIT_INDEX_FILE=$HOME/none
  refused 'Git tracks the target or does not ignore it'
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
  echo '!.env.x' >>"$DIR/.gitignore"
  TARGET=$DIR/.env.x env_plan 'A: {literal: a}'
  refused 'does not ignore it'
  allow "$DIR/.git/*" "$DIR/.env*"
  TARGET=$DIR/.git/.env env_plan 'A: {literal: a}'
  refused 'Git cannot tell'
  echo garbage >"$DIR/.git/HEAD"
  TARGET=$DIR/.env.plan env_plan 'A: {literal: a}'
  refused 'Git cannot tell whether it ignores the target: fatal: '
  rm -r "$DIR/.git"
  submit_file
}

@test "configuration of the repository runs no command" {
  project
  printf '#!/bin/bash\ntouch "%s/fired"\n' "$BATS_TEST_TMPDIR" >"$BATS_TEST_TMPDIR/hook"
  chmod +x "$BATS_TEST_TMPDIR/hook"
  git -C "$DIR" config core.fsmonitor "$BATS_TEST_TMPDIR/hook"
  # The bait works.
  git -C "$DIR" status >/dev/null 2>&1
  assert [ -e "$BATS_TEST_TMPDIR/fired" ]
  rm "$BATS_TEST_TMPDIR/fired"
  run_env 'done' 'A: {literal: a}'
  assert [ ! -e "$BATS_TEST_TMPDIR/fired" ]
}

@test "file that is not understood is refused" {
  local text problem
  while IFS='|' read -r text problem; do
    TEXT=$(printf '%b' "$text") run "$BASH" -c '. "$1/lib/steps/env-write.sh"
      env_merge "old:$TEXT"x PASSWORD || printf "%s\n" "$PROBLEM"' _ "$ROOT"
    assert_output --partial "$problem"
  done <<'EOF'
PASSWORD=CANARY1\nA=1\nexport PASSWORD=CANARY2\n|the target has PASSWORD more than once
A=1\nKEY="CANARY\nPASSWORD=x\n"\n|line 2 of the target is neither
KEY='CANARY\nPASSWORD=x\n'\n|line 1 of the target is neither
KEY=CANARY\\\nPASSWORD=x\n|line 1 of the target is neither
A=1 PASSWORD=CANARY\n|line 1 of the target is neither
A=$(cat <<X\nPASSWORD=CANARY\nX\n)\n|line 1 of the target is neither
PASSWORD = CANARY\n|line 1 of the target is neither
A=(a\nPASSWORD=CANARY)\n|line 1 of the target is neither
A=`true\nPASSWORD=CANARY`\n|line 1 of the target is neither
A=${X:-\nPASSWORD=CANARY}\n|line 1 of the target is neither
A=$'a\\'\nPASSWORD=CANARY'\n|line 1 of the target is neither
A="$(echo "\nPASSWORD=CANARY")"\n|line 1 of the target is neither
A="${X:-"\nPASSWORD=CANARY"}"\n|line 1 of the target is neither
A=1<<X\nPASSWORD=CANARY\nX\n|line 1 of the target is neither
CANARY\n|line 1 of the target is neither
EOF
}

@test "every written line can be read again, usual expansions too" {
  # shellcheck source=/dev/null
  . "$ROOT/lib/steps/env-write.sh"
  local line
  while IFS= read -r VALUE; do
    env_quote || fail "no form: $VALUE"
    env_merge "old:A=$QUOTE"$'\n'x B || fail "$QUOTE: $PROBLEM"
  done <<'EOF'
pa$
a`b
it's `x`
${X
$(x
a"b
a|b
EOF
  while IFS= read -r line; do
    env_merge "old:$line"$'\n'x B || fail "$line: $PROBLEM"
  done <<'EOF'
A=${HOME}/x
A="$(pwd)/x"
A="US$'s"
A=1 # $'5'
A={"a":1}
EOF
}

@test "target that cannot be changed closes the plan, without its content" {
  project
  start_unlocked
  printf 'A="CANARY\nPASSWORD=x"\n' >"$TARGET"
  submit_env "PASSWORD: $PASSWORD"
  assert_not_ready 'step 1: line 1 of the target is neither KEY=value on one line nor a comment'
  printf 'A=CANARY\0\n' >"$TARGET"
  submit_env "PASSWORD: $PASSWORD"
  assert_not_ready 'step 1: the target holds a NUL byte'
  head -c 16385 /dev/zero | tr '\0' '#' >"$TARGET"
  submit_env "PASSWORD: $PASSWORD"
  assert_not_ready 'step 1: the target is larger than 16 KiB'
  run stat -c %s "$TARGET"
  assert_output 16385
  run tty_out
  refute_output --partial 'Apply?'
  assert_no_canary
}

@test "temporary file is private from the start and removed on failure" {
  project
  printf 'A=1\n' >"$TARGET"
  rm "$BIN/mv"
  printf '#!/bin/bash\n[[ $* == *.env.plan* ]] || exec /usr/bin/mv "$@"\n/usr/bin/stat -c "%%a %%n" .env.plan* >"%s"\necho mv failed >&2\nexit 1\n' \
    "$BATS_TEST_TMPDIR/seen" >"$BIN/mv"
  chmod +x "$BIN/mv"
  chmod 644 "$TARGET"
  run_env failed "PASSWORD: $PASSWORD"
  assert_error 'the target cannot be replaced: mv failed'
  run cat "$BATS_TEST_TMPDIR/seen"
  assert_line --index 0 '644 .env.plan'
  assert_line --index 1 --regexp '^600 \.env\.plan\..{6}$'
  assert_files .env.plan .git .gitignore
  run cat "$TARGET"
  assert_output A=1
  assert_no_canary
}

@test "Git command, its error and an odd value are shown" {
  project
  edit_db '.items[0].login.password = "CANARY "'
  run_env 'done' "PASSWORD: $PASSWORD"
  run tty_out
  assert_line "$ git check-ignore -q -- $TARGET"
  assert_line 'PASSWORD: the value starts or ends with a space, tab or line break'
  rm "$TARGET"
  echo garbage >"$DIR/.git/HEAD"
  PATH=$BIN run "$BASH" -c '. "$1/lib/common.sh"; . "$1/lib/steps/env-write.sh"
    exec {TTY_OUT}>>"$COUNTERSIGN_TTY_OUT"
    ENV_PATHS=("$2"); target_enter "$2"' _ "$ROOT" "$TARGET"
  assert_failure 1
  run tty_out
  assert_line --regexp '^  err    fatal: '
  assert_line '  exit   128'
  assert_no_canary
}

@test "file system without permissions gets no value" {
  project
  rm "$BIN/mktemp"
  printf '#!/bin/bash\nfile=$(/usr/bin/mktemp "$@")\n[[ $1 == -d ]] || chmod 777 "$file"\nprintf "%%s\\n" "$file"\n' >"$BIN/mktemp"
  chmod +x "$BIN/mktemp"
  run_env failed "PASSWORD: $PASSWORD"
  assert_error 'does not keep permissions'
  assert_files .git .gitignore
  assert_no_canary
}

@test "full disk leaves the old file and no value elsewhere" {
  project
  { echo '# CANARY'; printf '#%.0s' {1..16000}; echo; } >"$TARGET"
  cp "$TARGET" "$BATS_TEST_TMPDIR/before"
  submit_env "PASSWORD: $PASSWORD"
  # A limit on the size of a file stands in for the full disk; only the target is to reach it.
  trap '' XFSZ
  start_unlocked
  wait_for_tty 'Apply?'
  : >"$FAKE_LOG"
  /usr/bin/prlimit --pid "$SERVE" --fsize=15000
  tty_feed y
  wait_for_state failed
  assert_error 'the new file cannot be written: File too large'
  run cmp "$BATS_TEST_TMPDIR/before" "$TARGET"
  assert_success
  assert_files .env.plan .git .gitignore
  assert_no_canary "$TARGET"
}

@test "signal during the write leaves a whole file and no temporary one" {
  local signal
  project
  rm "$BIN/mv"
  printf '#!/bin/bash\n[[ $* != *.env.plan* ]] || { touch "%s/moving"; /usr/bin/sleep 1; }\nexec /usr/bin/mv "$@"\n' \
    "$BATS_TEST_TMPDIR" >"$BIN/mv"
  chmod +x "$BIN/mv"
  for signal in HUP INT TERM; do
    : >"$COUNTERSIGN_TTY_OUT"
    submit_env "PASSWORD: $PASSWORD"
    start_unlocked
    wait_for_tty 'Apply?'
    tty_feed y
    timeout 10 bash -c 'until [[ -e $1/moving ]]; do sleep 0.05; done' _ "$BATS_TEST_TMPDIR"
    kill -s "$signal" -- "-$SERVE"
    wait "$SERVE" || :
    assert_files .env.plan .git .gitignore
    run cat "$TARGET"
    assert_output PASSWORD=CANARY-password-1
    assert_no_canary "$TARGET"
    run vault_status
    assert_output locked
    rm "$TARGET" "$BATS_TEST_TMPDIR/moving" "$file"
  done
}

@test "variables of the caller do not export a value" {
  project
  printf 'OLD=CANARY\n' >"$TARGET"
  export VALUE=a VALUE_NOTE=a QUOTE=a QUOTED=a NEW=a SEEN=a FACTS=a content=a rest=a line=a keys=a entries=a PROBLEM=a problem=a REPLACED=a todo=a
  run_env 'done' "PASSWORD: $PASSWORD"
  run cat "$TARGET"
  assert_output $'OLD=CANARY\nPASSWORD=CANARY-password-1'
  assert_no_canary "$TARGET"
}

@test "without an audit record nothing is written" {
  project
  rm "$BIN/jq"
  # Only the record of the write fails.
  printf '#!/bin/bash\n[[ $* != *"--arg event writing"* ]] || exit 1\nexec /usr/bin/jq "$@"\n' >"$BIN/jq"
  chmod +x "$BIN/jq"
  run_env failed "PASSWORD: $PASSWORD"
  assert_error 'the audit log cannot be written'
  assert_files .git .gitignore
  assert_no_canary
}

@test "a plan can show a secret and write two files" {
  project
  env_plan "A: $PASSWORD"
  printf '  - {id: b, op: bw-show, from: "bw:%s#notes"}\n  - {id: c, op: env-write, path: "%s", values: {A: {literal: a}}}\n' \
    "$REF" "$DIR/.env.apply" >>"$PLAN"
  submit_file
  start_unlocked
  wait_for_tty 'Apply?'
  run tty_out
  assert_line 'Shows you the note of Bitwarden "Infra/NAS admin".'
  assert_line 'The agent does not get it.'
  tty_feed y
  wait_for_tty 'any key hides it'
  tty_feed ''
  wait_for_state 'done'
  run cat "$DIR/.env.apply"
  assert_output A=a
  : >"$COUNTERSIGN_TTY_OUT"
  assert_no_canary "$TARGET"
}

@test "long path and literal cannot start a line of their own" {
  local pad
  project
  printf -v pad '%*s' 70 ''
  mkdir "$HOME/a${pad}Apply! (y"
  TARGET="$HOME/a${pad}Apply! (y/.env" submit_env "A: {literal: \"${pad}Shows you nothing.${pad}Apply?\"}"
  start_unlocked
  wait_for_tty 'Apply? [y/N/r'
  run bash -c 'grep -a -A 99 "^Plan" "$1" | grep -avE "^(Plan|  claimed|claimed|Writes \"|    |  A: |The agent learns|Apply\\? \\[y/N/r)"' _ "$COUNTERSIGN_TTY_OUT"
  assert_output ''
}
