# Omarchy Notch • custom edition

![Three Omarchy notches showing workspaces on the left, expanded music controls in the center, and system status on the right](screenshots/notch.png)

A snapshot of the customized Kashif Kamran notch and companion notification service. Both retain their original IDs and MIT licenses. Includes the launcher, control center, side panel, notification history, level meters, download progress, music visualizer and media controls.

## Install on Omarchy 4.x

Use an Omarchy desktop with Quickshell and Hyprland Lua bindings. For spectrum and download progress, have Python, python-gobject, xdg-user-dirs, fftw and parec available. Extract the archive and run this from the extracted omarchy-notch folder as your desktop user.

```bash
bash install.sh
```

The installer refuses to overwrite either existing plugin. It backs up bindings.lua and any existing shell.json under ~/.local/state/notch-backup.*, installs both plugins, replaces the bar, switches from stock notifications and OSD to the notch, appends shortcuts and restarts the shell. Keep the printed backup path.

## Use

- Hover the notch for music. The × pauses the displayed player if it supports pause and hides the card details until playback resumes.
- Click the notch for controls. Super+Space opens the launcher. Super+A opens the side panel. Escape closes overlays.
- Ctrl+Super+Alt+Space cycles the four notch styles.
- The key menu uses the host's omarchy-sudo-passwordless command if available. Installation leaves sudo settings unchanged. Enabling passwordless sudo lets any process running as you gain root access.

## Optional Google Chrome integration

To jump to the playing tab by clicking the track, run `bash chrome-tab.sh`. In chrome://extensions enable Developer mode, choose Load unpacked and select the directory printed by the script. The extension uses tabs and native messaging permissions. Playback controls work independently through MPRIS.

## Restore

Move both kashif.notch and kashif.notifications out of ~/.config/omarchy/plugins. Restore ~/.config/hypr/bindings.lua and ~/.config/omarchy/shell.json from the printed backup, merging any subsequent edits. If shell.json did not exist previously, move the generated one aside. Run `hyprctl reload` and `omarchy restart shell`. If installed, remove the Chrome extension and its ~/.config/google-chrome/NativeMessagingHosts/local.notch.music.json file.

Original projects by Kashif Kamran are [Omarchy Notch](https://github.com/Kashif-Kamran/omarchy-notch) and [Notch Notifications](https://github.com/Kashif-Kamran/omarchy-notch-notifications).
