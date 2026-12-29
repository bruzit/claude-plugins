# shellcheck shell=bash

# `unset` also drops an export attribute inherited from the caller.
unset ENV_PATHS SEEN NEW
ENV_PATHS=()
# Per step: the target file as reviewed, in the form of target_read.
# shellcheck disable=SC2034  # used in steps/
declare -A SEEN=()

env_config_file() {
  printf %s "${COUNTERSIGN_CONFIG_DIR:-$HOME/.config/countersign}/config.yaml"
}

# <where to put the copy>: patterns of the config -> ENV_PATHS, none without a config. Else -> PROBLEM.
env_config() {
  local file config
  ENV_PATHS=()
  PROBLEM='the config cannot be read or is larger than 64 KiB'
  file=$(env_config_file)
  [[ -e $file ]] || return 0
  { [[ -f $file ]] && head -c 65537 -- "$file" >"$1" && (($(stat -c %s "$1") <= 65536)); } || return 1
  config=$(yaml_read "$1" 'the config' 2>&1) || {
    PROBLEM=${config#countersign: }
    return 1
  }
  PROBLEM=$(printf %s "$config" | jq -r "$CLEAN"'
    if type != "object" then "must be a mapping"
    elif keys != ["env-write"] then "must have the key env-write and no other"
    elif ."env-write" | type != "object" or keys != ["paths"] then "env-write must have the key paths and no other"
    elif ."env-write".paths | type != "array" or any(.[]; type != "string" or (startswith("/") | not) or test(hidden))
    then "paths must be a list of absolute paths" else empty end
  ') || return 1
  if [[ $PROBLEM ]]; then
    PROBLEM="the config: $PROBLEM"
    return 1
  fi
  mapfile -t ENV_PATHS < <(printf %s "$config" | jq -r '."env-write".paths[]')
}

# As many slashes as the pattern: * does not match one.
path_allowed() {
  local pattern slashes=${1//[^\/]/}
  for pattern in "${ENV_PATHS[@]}"; do
    # shellcheck disable=SC2053  # a pattern
    [[ $1 != $pattern || $slashes != "${pattern//[^\/]/}" ]] || return 0
  done
  return 1
}

# Only for a subshell. <path>: enters its directory, so that a parent swapped later redirects nothing,
# or prints what forbids the file.
target_enter() {
  local dir=${1%/*} name=./${1##*/} up out rc=0
  if ! path_allowed "$1"; then
    echo "$(env_config_file) does not allow this path. Only the user changes that file, to allow it: env-write: {paths: [\"$1\"]}"
  elif ! { cd -P -- "${dir:-/}" && [[ $PWD == "${dir:-/}" ]]; } 2>/dev/null; then
    echo 'the directory is missing or its path has a symbolic link'
  elif [[ -L $name || (-e $name && ! -f $name) ]]; then
    echo 'the target is not a regular file'
  else
    up=$PWD
    until [[ -e $up/.git || -L $up/.git ]]; do
      [[ $up ]] || return 0
      up=${up%/*}
    done
    # The configuration of the repository can name commands: fsmonitor, or a transport to fetch missing objects.
    # A tracked file counts as not ignored.
    out=$(GIT_NO_LAZY_FETCH=1 GIT_ALLOW_PROTOCOL=none timeout 10 git --no-pager -c core.fsmonitor=false -c core.hooksPath=/dev/null \
      check-ignore -q -- "$name" </dev/null 2>&1) || rc=$?
    # `submit` has no terminal.
    if [[ ${TTY_OUT-} ]]; then
      say "\$ git check-ignore -q -- $1"
      [[ ! $out ]] || say "  err    $out"
      say "  exit   $rc"
    fi
    case $rc in
      0) return 0 ;;
      1) echo 'Git tracks the target or does not ignore it' ;;
      *) echo "Git cannot tell whether it ignores the target: ${out:-exit $rc}" ;;
    esac
  fi
  return 1
}

# <path>, after target_enter: `new:x` or `old:<content>x`, or what is wrong.
target_read() {
  local LC_ALL=C name=./${1##*/}
  local +x content
  [[ -e $name ]] || {
    printf new:x
    return
  }
  if ! content=$(timeout 5 head -c 16385 -- "$name" && printf x); then
    echo 'the target cannot be read'
  elif ((${#content} > 16385)); then
    echo 'the target is larger than 16 KiB'
  # Bash drops NUL bytes.
  elif [[ $((${#content} - 1)) != "$(stat -c %s -- "$name")" ]]; then
    echo 'the target holds a NUL byte or is being changed'
  else
    printf 'old:%s' "$content"
    return
  fi
  return 1
} 2>/dev/null

# <path> <target as reviewed>: NEW -> the file, or prints what went wrong. Signals wait until the end.
target_write() (
  trap '' HUP INT QUIT TERM
  exec 2>/dev/null
  target_enter "$1" || exit 1
  name=./${1##*/}
  if ! tmp=$(mktemp "$name.XXXXXX" 2>&1); then
    echo "no file can be created in the directory: $tmp"
    exit 1
  elif [[ $(stat -c %a -- "$tmp") != 600 ]]; then
    echo 'the file system of the target does not keep permissions'
  # In a subshell: what a full disk does not take must not stay in a buffer that a later echo writes elsewhere.
  elif ! err=$( (printf %s "$NEW" >"$tmp") 2>&1); then
    echo "the new file cannot be written: ${err##*: }"
  elif [[ $(target_read "$1") != "$2" ]]; then
    echo 'the target changed after the review'
  elif err=$(mv -fT -- "$tmp" "$name" 2>&1); then
    exit 0
  else
    echo "the target cannot be replaced: $err"
  fi
  rm -f -- "$tmp"
  exit 1
)
