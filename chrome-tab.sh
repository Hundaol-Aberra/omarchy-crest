#!/usr/bin/env bash
set -euo pipefail
python - <<'PY'
import json, pathlib
config = pathlib.Path.home()/".config"
plugin = config/"omarchy/plugins/kashif.notch"
assert (plugin/"music-tab.py").is_file(), "Install the notch first"
host = config/"google-chrome/NativeMessagingHosts/local.notch.music.json"
host.parent.mkdir(parents=True, exist_ok=True)
with host.open("x") as f:
    json.dump(dict(name="local.notch.music", description="Omarchy music tab selector",
                   path=str(plugin/"music-tab.py"), type="stdio",
                   allowed_origins=["chrome-extension://aceobmpjhfpmiknppiojdhkoncmpmkbm/"]), f, indent=2)
print("Load unpacked in chrome://extensions from", plugin/"music-tab")
PY
