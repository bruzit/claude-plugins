# shellcheck shell=bash

# `unset` also drops an export attribute inherited from the caller.
unset QUOTE QUOTED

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
