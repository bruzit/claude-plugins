# shellcheck shell=bash

die() {
  printf 'countersign: %s\n' "$1" >&2
  exit "${2:-1}"
}

# jq: replaces control characters and what is invisible, such as direction overrides and zero-width characters.
CLEAN='def hidden: "[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]"; def clean: gsub(hidden; "?");'

sanitize() {
  jq -Rr --unbuffered "$CLEAN clean"
}

# A closed terminal must not stop the caller: the vault still has to be locked.
say() {
  printf '%s\n' "$1" | sanitize >&"$TTY_OUT" || :
}
