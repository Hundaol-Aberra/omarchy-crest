// Hide only recognized confirmations. Unknown senders and failures stay visible.
function shouldShow(n) {
    if (!n || !n.timestamp || Array.isArray(n)) return false
    if (Number(n.urgency) >= 2) return true
    var title = String(n.summary || "").trim()
    var app = String(n.app || "").trim()
    if (/error|fail|warn|could not|unable|unsaved|denied|lost|disconnect|low battery/i.test(n.body || "")) return true
    if (app === "NetworkManager Applet") return !/^Connection Established[.!]?$/i.test(title)
    if (app === "omasnap") return !/^Screenshot (saved|copied|saved and copied)[.!]?$/i.test(title)
    if (app !== "omarchy-action" && app !== "Omarchy") return true
    return !/^(Workspace layout set to (tiling|scrolling|floating|dwindle)|Copied (text from selection|text|image|screenshot) to clipboard|Screenshot (saved|copied|saved and copied)|(Night light|Idle locking|Do not disturb|Touchpad|Caps Lock|Num Lock|Tiling|Gaps|Window gaps|Window borders) (enabled|disabled|on|off))[.!]?$/i.test(title)
}
