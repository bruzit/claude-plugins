# shellcheck shell=bash

# `unset` also drops an export attribute inherited from the caller.
unset ALLOWED SEEN NEW
ALLOWED=()
# Per step: the target file as reviewed, in the form of target_read.
declare -A SEEN=()

config_file() {
  printf %s "${COUNTERSIGN_CONFIG_DIR:-$HOME/.config/countersign}/config.yaml"
}

# <where to put the copy>: "<step type> <pattern>" of the config -> ALLOWED, none without a config.
# Else -> PROBLEM.
config_read() {
  local file config
  ALLOWED=()
  PROBLEM='the config cannot be read or is larger than 64 KiB'
  file=$(config_file)
  [[ -e $file ]] || return 0
  { [[ -f $file ]] && head -c 65537 -- "$file" >"$1" && (($(stat -c %s "$1") <= 65536)); } || return 1
  config=$(yaml_read "$1" 'the config' 2>&1) || {
    PROBLEM=${config#countersign: }
    return 1
  }
  PROBLEM=$(printf %s "$config" | jq -r "$CLEAN"'
    def unknown($known): keys - $known | .[] | "unknown key \(.[:50] | clean), a newer version of countersign may be needed";
    first(
      if type != "object" or . == {} then "must be a mapping with env-write or file-write"
      else
        unknown(["env-write", "file-write"]),
        (to_entries[] | "\(.key): " + (.value
          | if type != "object" then "must be a mapping with paths"
            else
              unknown(["paths"]),
              (select(.paths | type != "array" or any(.[]; type != "string" or (startswith("/") | not) or test(hidden)))
                | "paths must be a list of absolute paths")
            end))
      end)
  ') || return 1
  if [[ $PROBLEM ]]; then
    PROBLEM="the config: $PROBLEM"
    return 1
  fi
  mapfile -t ALLOWED < <(printf %s "$config" | jq -r 'to_entries[] | "\(.key) \(.value.paths[])"')
}

# "<step type> <path>". As many slashes as the pattern: * does not match one.
path_allowed() {
  local pattern slashes=${1//[^\/]/}
  for pattern in "${ALLOWED[@]}"; do
    # shellcheck disable=SC2053  # a pattern
    [[ $1 != $pattern || $slashes != "${pattern//[^\/]/}" ]] || return 0
  done
  return 1
}

# Only for a subshell. <step type> <path>: enters its directory, so that a parent swapped later redirects nothing,
# or prints what forbids the file.
target_enter() {
  local dir=${2%/*} name=./${2##*/} up out rc=0
  if ! path_allowed "$1 $2"; then
    echo "$(config_file) does not allow this path. Only the user changes that file, to allow it: $1: {paths: [\"$2\"]}"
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
      say "\$ git check-ignore -q -- $2"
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

# <step type> <path> <target as reviewed>: NEW -> the file, or prints what went wrong. Signals wait until the end.
target_write() (
  trap '' HUP INT QUIT TERM
  exec 2>/dev/null
  target_enter "$1" "$2" || exit 1
  name=./${2##*/}
  # The ending stays last, so that a rule such as *.pem also covers what `kill -9` leaves behind.
  tmp=$name.XXXXXX
  [[ $name != ./?*.* ]] || tmp=${name%.*}.XXXXXX.${name##*.}
  if ! tmp=$(mktemp "$tmp" 2>&1); then
    echo "no file can be created in the directory: $tmp"
    exit 1
  elif [[ $(stat -c %a -- "$tmp") != 600 ]]; then
    echo 'the file system of the target does not keep permissions'
  # In a subshell: what a full disk does not take must not stay in a buffer that a later echo writes elsewhere.
  elif ! err=$( (printf %s "$NEW" >"$tmp") 2>&1); then
    echo "the new file cannot be written: ${err##*: }"
  elif [[ $(target_read "$2") != "$3" ]]; then
    echo 'the target changed after the review'
  elif err=$(mv -fT -- "$tmp" "$name" 2>&1); then
    exit 0
  else
    echo "the target cannot be replaced: $err"
  fi
  rm -f -- "$tmp"
  exit 1
)

# <number> <step as JSON>: looks at the target of the step -> SEEN, or PROBLEM.
target_look() {
  local op path
  PROBLEM='cannot read the step'
  { op=$(printf %s "$2" | jq -r .op) && path=$(printf %s "$2" | jq -r .path); } || return 1
  SEEN[$1]=$(target_enter "$op" "$path" && target_read "$path") || {
    PROBLEM=${SEEN[$1]}
    return 1
  }
}

# <command> <exit code> <text>
target_failed() {
  unset VALUE NEW
  say "$3"
  printf '%s\n' "$3" >"$STATE/spool/work/err"
  step_failed "$1" "$2"
  return 1
}

# <form> <reference> <name of the value in messages>: bw_value that says what is odd about the value.
target_value() {
  local rc=0
  bw_value "$1" "$2" || rc=$?
  if [[ $rc != 0 ]]; then
    unset VALUE
    step_failed "$VALUE_COMMAND" "$rc"
    return 1
  fi
  [[ $VALUE ]] || target_failed "$VALUE_COMMAND" 0 "$3: ${VALUE_NOTE:-no readable value}" || return 1
  # Behind its length.
  [[ $VALUE_NOTE != *'; '* ]] || say "$3: the value ${VALUE_NOTE#*; }"
}

# <number> <step as JSON>: NEW -> the target as it was seen in the review.
target_replace() {
  local op path problem
  { op=$(printf %s "$2" | jq -r .op) && path=$(printf %s "$2" | jq -r .path); } || return 1
  if ! audit writing "$2"; then
    problem='the audit log cannot be written'
  elif problem=$(target_write "$op" "$path" "${SEEN[$1]}"); then
    unset NEW
    return
  fi
  target_failed "$op $path" 1 "$problem"
}
