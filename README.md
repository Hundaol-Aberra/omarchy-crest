# Omarchy Notch • custom edition

![Three Omarchy notches showing workspaces on the left, expanded music controls in the center, and system status on the right](screenshots/notch.png)

A snapshot of the customized Kashif Kamran notch and companion notification service. Both retain their original IDs and MIT licenses. Includes the launcher, control center, side panel, notification history, level meters, download progress, music visualizer and media controls.

## Step-by-step installation on Omarchy 4.x

### 1. Check your desktop

Open a terminal in your Omarchy session. Run these commands as your desktop user.

```bash
command -v omarchy omarchy-shell hyprctl qs
test -f ~/.config/hypr/bindings.lua && echo "Lua bindings found"
```

You should see four command paths and `Lua bindings found`. This plugin needs Omarchy’s Quickshell desktop and Hyprland Lua bindings. If anything is missing, check your Omarchy installation before continuing.

### 2. Install the dependencies

Git downloads the source. NetworkManager provides `nmcli` for Wi-Fi. The remaining packages support the visualizer, download progress and Python helpers.

```bash
sudo pacman -S --needed git networkmanager python python-gobject xdg-user-dirs fftw libpulse
```

### 3. Download the plugin

```bash
git clone https://github.com/Hundaol-Aberra/omarchy-notch.git
cd omarchy-notch
```

Alternatively, choose **Code → Download ZIP** on GitHub, extract the archive and open a terminal in the folder containing `install.sh`.

### 4. Run the installer

The installer replaces the bar, enables the bundled notification service, disables the stock notifications and on-screen display, adds shortcuts and restarts the shell. Run it **without sudo**.

```bash
bash install.sh
```

Save the backup path printed in the terminal. It contains your original Hyprland bindings and any existing Omarchy shell configuration.

If you see **Already installed**, the installer stopped to protect your files. For a reinstall, move the existing `kashif.notch` and `kashif.notifications` folders out of `~/.config/omarchy/plugins/` to a safe backup location, then rerun the installer. Keep your original pre-installation backup for restoring the desktop. Updating the Git checkout alone does not update installed files.

### 5. Check the result

Look for the three notches at the top of the screen. Press **Super+A** to open the side panel and **Escape** to close it. Click the Wi-Fi icon on the right and use the circular arrow to refresh nearby networks. The same button appears on the center control panel’s Wi-Fi page.

If the bar has not changed, run `omarchy restart shell`. See [Restore](#restore) to undo the installation.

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
