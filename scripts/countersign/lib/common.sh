# shellcheck shell=bash

die() {
  printf 'countersign: %s\n' "$1" >&2
  exit "${2:-1}"
}

# jq: replaces control characters and direction overrides.
CLEAN='def clean: gsub("[\\p{Cc}\\x{200E}\\x{200F}\\x{202A}-\\x{202E}\\x{2066}-\\x{2069}]"; "?");'

sanitize() {
  jq -Rr --unbuffered "$CLEAN clean"
}

# A closed terminal must not stop the caller: the vault still has to be locked.
say() {
  printf '%s\n' "$1" | sanitize >&"$TTY_OUT" || :
}
