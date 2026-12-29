#!/usr/bin/bash
# Bring the existing Telegram window forward after it handles ActionInvoked.
set -eu
sleep 0.16
row=$(hyprctl clients -j | jq -r '
  map(select((.class | ascii_downcase) == "org.telegram.desktop" and .mapped))
  | sort_by(.focusHistoryID) | first | select(.) | [.address, .workspace.name] | @tsv')
[[ -n $row ]] || exit 0
IFS=$'\t' read -r address workspace <<< "$row"
[[ $address =~ ^0x[[:xdigit:]]+$ ]] || exit 1
if [[ $workspace == special:scratchpad ]] && ! hyprctl monitors -j | jq -e 'any(.[]; .specialWorkspace.name == "special:scratchpad")' >/dev/null; then
  hyprctl dispatch 'hl.dsp.workspace.toggle_special("scratchpad")' >/dev/null
fi
hyprctl dispatch "hl.dsp.focus({ window = \"address:$address\" })" >/dev/null
