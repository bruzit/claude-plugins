# shellcheck shell=bash

die() {
  printf 'countersign: %s\n' "$1" >&2
  exit "${2:-1}"
}

# Replaces control characters and direction overrides, line by line.
sanitize() {
  jq -Rr --unbuffered 'gsub("[\\p{Cc}\\x{200E}\\x{200F}\\x{202A}-\\x{202E}\\x{2066}-\\x{2069}]"; "?")'
}

# A closed terminal must not stop the caller: the vault still has to be locked.
say() {
  printf '%s\n' "$1" | sanitize >&"$TTY_OUT" || :
}
