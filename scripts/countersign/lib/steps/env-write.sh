# shellcheck shell=bash

# `unset` also drops an export attribute inherited from the caller.
unset ENV_PATHS SEEN QUOTE QUOTED NEW
ENV_PATHS=()
# Per step: the target file as reviewed, in the form of target_read.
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

# VALUE -> QUOTE: the plainest form that `source` of Bash and `dotenv` of direnv read alike. Fails when there is none.
env_quote() {
  local LC_ALL=C backslash=\\ char
  if [[ $VALUE =~ ^[A-Za-z0-9_@%+=:,./-]*$ ]]; then
    QUOTE=$VALUE
  elif [[ $VALUE != *\'* ]]; then
    QUOTE="'$VALUE'"
  # In double quotes direnv expands $ even behind a backslash and turns \n and \r into line breaks.
  elif [[ $VALUE != *'$'* && $VALUE != *"$backslash"[nr]* ]]; then
    QUOTE=$VALUE
    for char in "$backslash" '"' '`'; do
      QUOTE=${QUOTE//"$char"/"$backslash$char"}
    done
    QUOTE="\"$QUOTE\""
  else
    return 1
  fi
}

# Expansions can go on in the next line although the quotes look closed: with -n Bash parses and runs nothing.
line_complete() {
  [[ $1 != *[\$\`]* ]] || printf '%s\n' "$1" | BASH_ENV='' "$BASH" -n 2>/dev/null
}

# <target as reviewed> <key…>: with the lines of these keys, whose values are in QUOTED -> NEW, REPLACED, KEPT.
# Else -> PROBLEM. A line that is not understood could be the middle of a value, so it is refused.
env_merge() {
  local LC_ALL=C rest=${1#????} line end key number=0
  local assignment='^([[:blank:]]*(export[[:blank:]]+)?)([A-Za-z_][A-Za-z0-9_.]*)=([^[:space:]'\''"\\|&;()<>]|\\.|'\''[^'\'']*'\''|"([^"\\]|\\.)*")*([[:space:]]+(#.*)?)?$'
  local -A todo=()
  NEW='' REPLACED=() KEPT=0
  rest=${rest%x}
  for key in "${@:2}"; do todo[$key]=1; done
  while [[ $rest ]]; do
    line=${rest%%$'\n'*} end=
    [[ $line == "$rest" ]] || end=$'\n'
    rest=${rest:${#line}+${#end}}
    number=$((number + 1))
    if [[ $line =~ $assignment ]] && line_complete "$line"; then
      key=${BASH_REMATCH[3]}
      if [[ ${todo[$key]-} == 1 ]]; then
        todo[$key]='done'
        REPLACED+=("$key")
        NEW+="${BASH_REMATCH[1]}$key=${QUOTED[$key]-}"$'\n'
        continue
      elif [[ ${todo[$key]-} ]]; then
        PROBLEM="the target has $key more than once"
        return 1
      fi
    elif [[ ! $line =~ ^[[:space:]]*(#.*)?$ ]]; then
      PROBLEM="line $number of the target is neither KEY=value on one line nor a comment"
      return 1
    fi
    NEW+=$line$end
    KEPT=$((KEPT + 1))
  done
  for key in "${@:2}"; do
    [[ ${todo[$key]} == 1 ]] || continue
    [[ ! $NEW || $NEW == *$'\n' ]] || NEW+=$'\n'
    NEW+="$key=${QUOTED[$key]-}"$'\n'
  done
}

# <number> <step as JSON>: what the review says about the target -> FACTS, or PROBLEM.
env_prepare() {
  local path keys
  local -A QUOTED=()
  PROBLEM='cannot read the step'
  path=$(printf %s "$2" | jq -r .path) || return 1
  mapfile -t keys < <(printf %s "$2" | jq -r '.values | keys_unsorted[]')
  SEEN[$1]=$(target_enter "$path" && target_read "$path") || {
    PROBLEM=${SEEN[$1]}
    return 1
  }
  env_merge "${SEEN[$1]}" "${keys[@]}" || return 1
  FACTS+=$(jq -cn --arg seen "${SEEN[$1]:0:3}" --arg kept "$KEPT" '{new: ($seen == "new"), $kept, replaced: $ARGS.positional}' \
    --args -- "${REPLACED[@]}")$'\n'
}

# <command> <exit code> <text>
env_failed() {
  unset VALUE
  say "$3"
  printf '%s\n' "$3" >"$STATE/spool/work/err"
  step_failed "$1" "$2"
  return 1
}

# <number> <step as JSON>: all values first, then the file at once.
env_write() {
  local path entries i key rc problem keys=()
  local -A QUOTED=()
  path=$(printf %s "$2" | jq -r .path) || return 1
  # Three lines each: key, `from` or `literal`, text. The plan check lets no line break in.
  mapfile -t entries < <(printf %s "$2" | jq -r '.values | to_entries[] | .key, (.value | keys[0], .[])')
  for ((i = 0; i < ${#entries[@]}; i += 3)); do
    key=${entries[i]} rc=0
    if [[ ${entries[i + 1]} == literal ]]; then
      VALUE=${entries[i + 2]}
    else
      bw_value line "${entries[i + 2]}" || rc=$?
      if [[ $rc != 0 ]]; then
        unset VALUE
        step_failed "$VALUE_COMMAND" "$rc"
        return 1
      fi
      [[ $VALUE ]] || env_failed "$VALUE_COMMAND" 0 "$key: ${VALUE_NOTE:-no readable value}" || return 1
    fi
    # What is odd about a value, behind its length.
    [[ ${entries[i + 1]} == literal || $VALUE_NOTE != *'; '* ]] || say "$key: the value ${VALUE_NOTE#*; }"
    env_quote || env_failed "env-write $path" 1 "$key: Bash and direnv have no common form for this value" || return 1
    QUOTED[$key]=$QUOTE
    keys+=("$key")
  done
  unset VALUE QUOTE
  if ! env_merge "${SEEN[$1]}" "${keys[@]}"; then
    problem=$PROBLEM
  elif ! audit writing "$2"; then
    problem='the audit log cannot be written'
  elif problem=$(target_write "$path" "${SEEN[$1]}"); then
    unset NEW
    return
  fi
  unset NEW
  env_failed "env-write $path" 1 "$problem"
}
