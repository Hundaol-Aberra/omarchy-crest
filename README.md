# Omarchy Crest

Three notches at the top of your Omarchy desktop put workspaces on the left, music and controls in the center, and system status on the right.

![Three Omarchy notches showing workspaces on the left, expanded music controls in the center, and system status on the right](screenshots/notch.png)

A snapshot of the customized Kashif Kamran notch and companion notification service. Both retain their original IDs and MIT licenses. Includes the launcher, control center, side panel, notification history, level meters, download progress, music visualizer and media controls.

## Theme gallery

**Catppuccin Latte**

![Crest in Catppuccin Latte with light gray panels over a peach and pink gradient](screenshots/catppuccin-latte.png)

**Gruvbox**

![Crest in Gruvbox with warm cream icons against a woodland painting](screenshots/gruvbox.png)

**Tokyo Night**

![Crest in Tokyo Night with purple panels against fiery clouds](screenshots/tokyo-night.png)

**Nord**

![Crest in Nord with cool blue accents against dark shutters](screenshots/nord.png)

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
git clone https://github.com/Hundaol-Aberra/omarchy-crest.git
cd omarchy-crest
```

Alternatively, choose **Code → Download ZIP** on GitHub, extract the archive and open a terminal in the folder containing `install.sh`.

### 4. Run the installer

The installer replaces the bar, enables the bundled notification service, disables the stock notifications and on-screen display, adds shortcuts and restarts the shell. Run it **without sudo**.

```bash
bash install.sh
```

Save the backup path printed in the terminal. It contains your original Hyprland bindings and any existing Omarchy shell configuration.

If you see **Already installed**, follow [Update an existing installation](#update-an-existing-installation).

### 5. Check the result

Look for the three notches at the top of the screen. Press **Super+A** to open the side panel and **Escape** to close it. Click the Wi-Fi icon on the right and use the circular arrow to refresh nearby networks. The same button appears on the center control panel’s Wi-Fi page.

If the bar has not changed, run `omarchy restart shell`. See [Restore](#restore) to undo the installation.

## Update an existing installation

The installer copies both plugins into your desktop configuration. Pulling new commits only updates the source folder. Keep the backup from your **first** installation so you can restore the original desktop later.

1. Open a terminal in the folder you cloned in step 3. Run `git pull --ff-only`. If you used a ZIP, download and extract a fresh copy instead. Confirm you can see `install.sh` and `plugins/` before continuing.
2. Save your installed copies outside the active plugins folder. This also preserves any local edits.

   ```bash
   (
     set -e
     plugins="$HOME/.config/omarchy/plugins"
     mkdir -p "$HOME/.local/state"
     backup=$(mktemp -d "$HOME/.local/state/notch-update.XXXXXXXX")
     echo "Previous plugins saved in $backup"
     for id in kashif.notch kashif.notifications; do
       if [ -e "$plugins/$id" ] || [ -L "$plugins/$id" ]; then
         mv "$plugins/$id" "$backup/"
       fi
     done
   )
   ```

3. Once the move succeeds, run `bash install.sh` from the same terminal. The installer skips the shortcut block if it already exists.
4. Press **Super+A** to verify the side panel opens. Compare any customizations in your saved copies before reapplying them. If installation fails, move any partially installed plugin folders aside and return the saved folders to `~/.config/omarchy/plugins/`, then run `hyprctl reload` and `omarchy restart shell`.

## Use

- Hover the notch for music. The × pauses the displayed player if it supports pause and hides the card details until playback resumes.
- Click the notch for controls. Super+Space opens the launcher. Super+A opens the side panel. Escape closes overlays.
- Ctrl+Super+Alt+Space cycles the four notch styles.
- The key menu uses the host's omarchy-sudo-passwordless command if available. Installation leaves sudo settings unchanged. Enabling passwordless sudo lets any process running as you gain root access.

## Optional Google Chrome integration

Playback controls work through MPRIS. To also jump to the playing Chrome tab when you click a track, follow these steps.

1. After installing the notch, run `bash chrome-tab.sh` from the source folder. Copy the folder path it prints.
2. Open `chrome://extensions` in Google Chrome and enable **Developer mode**.
3. Click **Load unpacked** and select the printed folder. The extension uses tabs and native messaging permissions.
4. Play music in a Chrome tab, switch to another tab and click the track in the notch to test it.

## Restore

1. Locate the **original** backup printed during installation. Run `ls -dt ~/.local/state/notch-backup.*` to list backups, newest first. Check the contents before restoring.
2. Move `kashif.notch` and `kashif.notifications` out of `~/.config/omarchy/plugins/`. You can use the backup command in [Update an existing installation](#update-an-existing-installation).
3. Restore the original `bindings.lua` to `~/.config/hypr/` and `shell.json` to `~/.config/omarchy/`. Merge any edits you made since installation. If the original backup has no `shell.json`, move the generated file aside.
4. Run `hyprctl reload` followed by `omarchy restart shell`. Confirm your previous bar and shortcuts are back.
5. If you enabled Chrome integration, remove the extension from `chrome://extensions` and move `~/.config/google-chrome/NativeMessagingHosts/local.notch.music.json` out of that folder.

Original projects by Kashif Kamran are [Omarchy Notch](https://github.com/Kashif-Kamran/omarchy-notch) and [Notch Notifications](https://github.com/Kashif-Kamran/omarchy-notch-notifications).
