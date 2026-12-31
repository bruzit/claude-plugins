# shellcheck shell=bash

# jq: a URL without login and query, which can hold a password or token.
URL='def url: sub("^(?<scheme>[^/?#]*//)[^/?#]*@"; .scheme) | split("?")[0] // "" | split("#")[0] // "";'

# jq: the match detection of a URL. Without a number the default of the user applies.
MATCH='def match_name: if . == null then "default" else {"0": "base domain", "1": "host", "2": "starts with", "3": "exact",
  "4": "regular expression", "5": "never"}[tostring] // "unknown" end;'

snapshot_delete() {
  rm -f "$STATE/snapshot.json" "$STATE/snapshot.tmp"
}

# What an agent may see. Every object is built from named keys and every value must be text:
# a key, type or shape that is not known here is left out.
snapshot_build() {
  bw_run sync >/dev/null || return 1
  # Signals ignored: else a closed terminal ends this subshell but not `bw`, which would outlive the lock.
  # The error messages of jq can quote its input.
  { trap '' HUP INT QUIT TERM; bw_run list folders && bw_run list items; } | jq -nc "$URL$MATCH"'
    def text: strings // null;
    def set: . != null and . != "";
    def secret: {secret: true, set: set};
    def field:
      ({"0": "text", "1": "hidden", "2": "boolean", "3": "linked"}[.type | tostring] // "other") as $type
      | {name: (.name | text), type: $type}
      + if $type == "text" or $type == "boolean" then {value: (.value | text)}
        else {value: null, set: (.value | set)} end;
    def item($folders):
      ({"1": "login", "2": "note", "3": "card", "4": "identity", "5": "sshkey"}[.type | tostring] // "other") as $type
      | (.folderId | text) as $folder
      | {id: (.id | text), type: $type, name: (.name | text), folder_id: $folder,
          folder: (first($folders[] | select(.id == $folder).name) // null), revision: (.revisionDate | text)}
      + if $type == "login" then {username: (.login.username | text), uris: [.login.uris[]?.uri | strings | url],
          uri_match: [.login.uris[]? | select(.uri | type == "string") | .match | match_name], password: (.login.password | secret), totp: (.login.totp | secret)} else {} end
      + if $type == "login" or $type == "note" then {notes: (.notes | secret), fields: [.fields[]? | field]} else {} end;

    [input[] | select((.id // "") != "") | {id: (.id | text), name: (.name | text)}] as $folders
    | {folders: $folders, items: [input[] | item($folders)]}
  ' >"$STATE/snapshot.tmp" 2>/dev/null || return 1
  mv "$STATE/snapshot.tmp" "$STATE/snapshot.json"
}

snapshot_refresh() {
  snapshot_build || {
    snapshot_delete
    say 'Bitwarden cannot be read: no list for sessions until the next plan or a restart.'
    return 1
  }
}

# ls [<folder>] | find <text> | show <ref>
snapshot_print() {
  local file out
  { serve_running && exec {file}<"$STATE/snapshot.json"; } 2>/dev/null || die 'serve is not running or not unlocked yet' 3
  out=$(jq -r --arg command "$1" --arg text "${2-}" "$CLEAN"'
    def line: ["bw:" + .id, ([.folder, .name] | map(values) | join("/")), .username]
      | map(select(. != null and . != "")) | join("  ") | clean;
    ($text | rtrimstr("/")) as $folder
    | def inside: $folder == "" or . == $folder or (. // "" | startswith($folder + "/"));
    (select($command == "ls") | .folders[].name | strings | select(inside) + "/" | clean),
    (.items[]
    | if $command == "show" then select("bw:" + .id == ($text | split("#")[0])) | walk(if type == "string" then clean else . end)
      elif $command == "ls" then select(.folder | inside) | line
      else
        select([.name, .username, .uris[]?] | any(.[] | strings | ascii_downcase; contains($text | ascii_downcase))) | line
      end)
  ' <&"$file")
  [[ $out || $1 != show ]] || die 'no such entry'
  [[ ! $out ]] || printf '%s\n' "$out"
}
