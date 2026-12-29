# shellcheck shell=bash

# <number> <step as JSON>: what the review says about the target -> FACTS, or PROBLEM.
file_prepare() {
  target_look "$1" "$2" || return 1
  local LC_ALL=C
  # Without the marks of target_read: `old:` and x.
  FACTS+=$(jq -cn --arg seen "${SEEN[$1]:0:3}" --arg size "$((${#SEEN[$1]} - 5))" '{new: ($seen == "new"), $size}')$'\n'
}

# <number> <step as JSON>
file_write() {
  local ref path
  { ref=$(printf %s "$2" | jq -r .from) && path=$(printf %s "$2" | jq -r .path); } || return 1
  target_value file "$ref" "$path" || return 1
  # shellcheck disable=SC2034  # used in target.sh
  NEW=$VALUE
  unset VALUE
  target_replace "$1" "$2"
}
