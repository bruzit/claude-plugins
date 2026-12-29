# shellcheck shell=bash
# shellcheck disable=SC2154  # set by run and submit_file

# For the steps that write TARGET, a file in DIR: a repository that ignores .env files and keys.
project() {
  # shellcheck disable=SC2034  # used in the tests
  DIR=$HOME/example TARGET=$HOME/example/${1:-.env.plan}
  mkdir "$DIR"
  git init -q "$DIR"
  printf '.env\n.env.*\n*.pem\n' >"$DIR/.gitignore"
  allow env-write "$HOME/*/.env*"
}

# <step type> <pattern…>: the whole config
allow() {
  printf '%s:\n  paths:\n' "$1" >"$COUNTERSIGN_CONFIG_DIR/config.yaml"
  printf '    - "%s"\n' "${@:2}" >>"$COUNTERSIGN_CONFIG_DIR/config.yaml"
}

# <state>: submits the plan, approves it and waits.
run_plan() {
  local asked
  asked=$(grep -aoF 'Apply? [' "$COUNTERSIGN_TTY_OUT" | wc -l)
  submit_file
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
  run jq -r '.steps[] | .error.stderr // empty | .[]' <<<"$output"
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
