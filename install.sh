#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
config="$HOME/.config"
dest="$config/omarchy/plugins"
bindings="$config/hypr/bindings.lua"
ids=(kashif.notifications kashif.notch)
for cmd in omarchy hyprctl python; do command -v "$cmd" >/dev/null || { echo "Missing $cmd" >&2; exit 1; }; done
[[ -f "$bindings" ]] || { echo "Omarchy with Hyprland Lua bindings is required." >&2; exit 1; }
for id in "${ids[@]}"; do
  [[ -f plugins/$id/manifest.json ]]
  if [[ -e "$dest/$id" || -L "$dest/$id" ]]; then
    echo "Already installed at $dest/$id. Move existing copies aside before installing." >&2
    exit 1
  fi
done
mkdir -p "$dest" "$HOME/.local/state"
backup=$(mktemp -d "$HOME/.local/state/notch-backup.XXXXXXXX")
echo "Original settings saved in $backup"
cp "$bindings" "$backup/"
if [[ -f "$config/omarchy/shell.json" ]]; then cp "$config/omarchy/shell.json" "$backup/"; fi
for id in "${ids[@]}"; do cp -R "plugins/$id" "$dest/"; done
chmod +x "$dest/kashif.notch/music-tab.py"
# 1. Bar: the notch replaces Omarchy's bar.
omarchy plugin enable kashif.notch

# 2. Notifications: the notch shows banners + history, so the stock corner toasts
#    and on-screen display step aside (the notch draws the OSD too).
omarchy plugin enable kashif.notifications
omarchy plugin disable omarchy.notifications || true
omarchy plugin disable omarchy.osd || true

# 3. Keybindings + blur: load the plugin's hypr/notch.lua from your bindings.lua.
if ! grep -q "kashif.notch/hypr/notch.lua" "$bindings" 2>/dev/null; then
  cat >>"$bindings" <<'EOF'

-- ── Notch + side panel (kashif.notch plugin): its keybindings and blur ──
local notch = os.getenv("HOME") .. "/.config/omarchy/plugins/kashif.notch/hypr/notch.lua"
local f = io.open(notch); if f then f:close(); dofile(notch) end   -- skipped if the plugin is removed
EOF
  echo "Added the notch keybindings to $bindings"
fi

hyprctl reload >/dev/null
omarchy restart shell
echo "Done. Try SUPER+SPACE (launcher), SUPER+A (side panel), Esc (close everything)."
