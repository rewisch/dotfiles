#!/bin/bash

# Lists pending package updates without installing anything.
# checkupdates syncs a private copy of the pacman DB, so the system DB (and
# therefore partial-upgrade safety) is untouched; yay -Qua only asks the AUR RPC.
#
# Output, one TSV row per package:   repo|aur <TAB> name <TAB> old <TAB> new
# Problems are reported as:          error <TAB> source <TAB> message
#
# Every bar (one per monitor) runs this, so runs are serialized and a result
# younger than 30s is reused; --force always checks again.

cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/rwietl-updates"
cache="$cache_dir/updates.tsv"
mkdir -p "$cache_dir"
exec 9>"$cache_dir/lock"
flock -w 120 9 || { printf 'error\tlock\tAnother update check is still running\n'; exit 0; }

if [[ $1 != --force && -f $cache ]] && (( $(date +%s) - $(stat -c %Y "$cache") < 30 )); then
  cat "$cache"
  exit 0
fi

{
repo=$(checkupdates --nocolor 2>/dev/null)
rc=$?
# checkupdates exits 0 with updates, 2 with none, anything else on failure.
if (( rc != 0 && rc != 2 )); then
  printf 'error\trepo\tCould not reach the package mirrors\n'
fi
while read -r name old _ new _; do
  [[ -n $name && -n $new ]] && printf 'repo\t%s\t%s\t%s\n' "$name" "$old" "$new"
done <<<"$repo"

if command -v yay >/dev/null && pacman -Qqm >/dev/null 2>&1; then
  if aur=$(timeout 20 yay -Qua --color never 2>/dev/null); then
    while read -r name old _ new _; do
      [[ -n $name && -n $new ]] && printf 'aur\t%s\t%s\t%s\n' "$name" "$old" "$new"
    done <<<"$aur"
  elif (( $? == 124 )); then
    printf 'error\taur\tThe AUR did not answer in time\n'
  fi
fi
} >"$cache.tmp"

mv "$cache.tmp" "$cache"
cat "$cache"
