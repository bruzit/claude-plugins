# shellcheck shell=bash

SHOWN=

value_hide() {
  [[ ! $SHOWN ]] || tty_print '\e[2J\e[?1049l'
  unset VALUE
  SHOWN=
}

# <step as JSON> <target>
step_show() {
  local ref id field what=item rc=0
  ref=$(printf %s "$1" | jq -r '.from[3:]') || return 1
  id=${ref%%#*} field=${ref#*#}
  [[ $field != totp ]] || what=totp
  bw_value "$what" "$id" "$field" || rc=$?
  if [[ $rc == 0 && ! $VALUE ]]; then
    echo 'no readable value' >"$STATE/spool/work/err"
  elif [[ $rc == 0 ]] && ! audit revealed "$1" 'done'; then
    echo 'the audit log cannot be written' >"$STATE/spool/work/err"
  elif [[ $rc == 0 ]]; then
    drain
    SHOWN=1
    tty_print '\e[?1049h\e[H\e[2J%s\n\n%s\n\n%s\nany key hides it' "$2" "$VALUE" "$VALUE_NOTE"
    IFS= read -r -s -n 1 -u "$TTY_IN" _ || quit 1
    value_hide
    drain
    return
  fi
  value_hide
  step_failed "bw get $what $id" "$rc"
  return 1
}
