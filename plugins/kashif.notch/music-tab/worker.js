function normalize(text) {
  return (text || "").normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim()
}

function choose(tabs, title, artist) {
  const audible = tabs.filter(t => t.audible && !t.mutedInfo?.muted)
  if (audible.length === 1) return audible[0]
  const song = normalize(title)
  if (!song) return
  const matches = (audible.length ? audible : tabs).filter(t => {
    const name = normalize(t.title)
    return name === song || (" " + name + " ").includes(" " + song + " ")
  })
  if (matches.length === 1) return matches[0]
  const byArtist = matches.filter(t => artist && normalize(t.title).includes(normalize(artist)))
  if (byArtist.length === 1) return byArtist[0]
}

async function focusMusic({title, artist}) {
  const tab = choose(await chrome.tabs.query({windowType:"normal"}), title, artist)
  if (!tab) return false
  await chrome.tabs.update(tab.id, {active:true})
  await chrome.windows.update(tab.windowId, {focused:true})
  return true
}

function connect() {
  const port = chrome.runtime.connectNative("local.notch.music")
  port.onMessage.addListener(async message => {
    let focused = false
    try { focused = await focusMusic(message) } catch {}
    port.postMessage({focused})
  })
  port.onDisconnect.addListener(() => {
    void chrome.runtime.lastError
    setTimeout(connect, 5000)
  })
}
chrome.runtime.onStartup.addListener(() => {})
chrome.runtime.onInstalled.addListener(() => {})
connect()
