# Astra Island

A compact Codex status panel for Hyprland. It follows the focused monitor, hides in fullscreen and expands on hover. Scroll or click the arrows to switch between active local chats.

<p align="center">
  <img src="docs/sessions.gif" width="520" alt="Astra expands from a compact pill, switches between two local Codex chats and folds back up.">
</p>

The previews use Astra’s built-in demo sessions on a dark background. Run `qs ipc -p . call astra demo` from the installed folder to try it on your desktop.

## Install

Use a terminal **inside Hyprland**. Keep the complete project folder somewhere permanent. The service runs directly from it. Run the installer as your normal desktop user.

| Desktop | Requirements |
| --- | --- |
| Omarchy | Hyprland with Lua configuration. Tested on Hyprland 0.57.2 with Quickshell 0.3.2. |
| Arch Linux and Arch derivatives such as EndeavourOS | The same Hyprland Lua setup and an active systemd user `graphical-session.target`. Tested with a stock configuration layout in isolation. |

Astra uses Hyprland APIs. A classic `hyprland.conf`-only setup, Sway, GNOME and KDE are outside the installer's scope. Use a local Codex client that writes session files under `~/.codex/sessions` for live activity.

### 1. Check dependencies

From the directory containing `shell.qml` and `install.sh`, run the read-only check.

```bash
chmod +x install.sh
./install.sh --check
```

On Omarchy, keep the existing Quickshell installation if the check passes. On Arch or EndeavourOS, install any missing packages with pacman, then repeat the check.

```bash
sudo pacman -S --needed quickshell qt6-declarative qt6-svg python python-websocket-client
```

Astra uses [Quickshell](https://archlinux.org/packages/extra/x86_64/quickshell/) at `/usr/bin/qs` and system Python 3.11 or newer. The installer checks the commands, Python imports, session and configuration. It does not install packages or change system files.

### 2. Start Astra

```bash
./install.sh
qs ipc -p . call astra demo
```

The installer enables login startup and starts Astra immediately. The five-scene demo returns to live activity automatically. Outside the demo the island stays hidden while idle. Restart your Codex client and start a new chat to pick up the progress instructions and notification hook.

For a simulated question, run `qs ipc -p . call astra preview`. Use `qs ipc -p . call astra live` to leave either preview. Preview controls never send actions to Codex.

### What changes

| User file | Change |
| --- | --- |
| `~/.config/systemd/user/astra-island.service` | Runs this folder's Quickshell configuration at graphical login. |
| `~/.config/hypr/looknfeel.lua` or `~/.config/hypr/hyprland.lua` | Adds an Astra-only layer rule for blur and animation, then reloads Hyprland. Omarchy's imported `looknfeel.lua` takes priority. |
| `~/.codex/AGENTS.md` | Requests step counts in visible progress updates across this user's local Codex projects. |
| `~/.codex/config.toml` | Adds the completion hook only when the top-level `notify` setting is absent. Existing notification commands stay in place. |

Astra respects `XDG_CONFIG_HOME` and `CODEX_HOME`. Use the same values for installation and removal. Existing files edited by the installer get a one-time `.before-astra` backup. The installer refuses to overwrite an unfamiliar service unit.

## Manage or remove

Run these commands from the same project folder. Rerun `./install.sh` after updating the files. It restarts the service and reuses the existing configuration blocks.

```bash
systemctl --user stop astra-island     # Pause
systemctl --user start astra-island    # Resume
systemctl --user status astra-island   # Check the service
journalctl --user -u astra-island -n 40 --no-pager
```

If the preflight fails, check `hyprctl configerrors` and `systemctl --user is-active graphical-session.target`. If the service runs but the demo is hidden, leave fullscreen and run the demo from the installed folder.

**Before moving or deleting the folder**, run the following command.

```bash
./install.sh --uninstall
```

This stops and disables Astra, removes its unit and removes the original marked blocks. Manually edited blocks may need manual cleanup. Project files, backups and Codex sessions stay on disk.

## Hover controls

Click the field and press Enter or Send to steer the displayed active turn. Esc closes the panel.
For an asynchronous question, click a suggestion or type a custom answer, then press Answer or Enter.
Astra presents pending questions one at a time. Clear the field to use Message instead.
Stop requires a second click within 3.5 seconds. Stopping does not undo previous actions.
Changing the selected chat, turn or question clears the draft.

<p align="center">
  <img src="docs/answer.gif" width="520" alt="A pending question opens in Astra. Selecting Ocean blue fills the answer field, then the demo confirms the simulated reply.">
</p>

For the English **Implement this plan?** menu in Codex CLI, Astra shows the tmux pane number and all three choices. Review the plan in that pane, select an option and press Answer. Clearing context starts a fresh thread. This feature uses the default local tmux server and checks the visible menu again before sending keys. Avoid typing in that pane while submitting. Copy mode, synchronized panes and unrecognized layouts are skipped. Use the terminal if the menu changes.

Other controls require the running local Codex app-server daemon and the system Python websocket-client package.
Actions use the local Unix socket with turn IDs. An inactive or independently running CLI session may be read-only.
Messages and answers become part of the Codex conversation. Standard permission requests stay in Codex.
Question titles and choices are visible in the expanded panel. Avoid sharing that area when working with sensitive information.

## Activity

| In progress | Complete |
| :---: | :---: |
| ![Two of five steps complete with the current task and next step visible](docs/progress.png) | ![All five steps complete with a summary and operation count](docs/complete.png) |

The local reader follows Codex session JSONL files.
Progress measures completed steps from visible milestone updates or a structured plan.
Without a total, the spinner and elapsed time replace the percentage.
The activity list uses completed operations and reported milestones. File counts only include explicit file-change events.
Turn completion means Codex finished responding. It does not certify a successful build.
Inactive turns expire after five minutes of silence, questions after two hours.
Finished turns remain available for 15 seconds. Hover to keep a result open until the pointer leaves.
The compact layer shrinks to 42 pixels tall. The working spinner uses the Codex asset provided by Omarchy. It turns once every nine seconds and tilts on new activity.
Astra listens for changes with Linux inotify, reconciles the session tree once per minute, and falls back to polling when watches are unavailable.

Commentary, project names and brief completion text can be visible to anyone viewing the screen.
Redaction is best effort. Pause Astra before sharing sensitive work.

The activity bars show local operations in seven consecutive five-second windows, newest on the right. Four or more operations fill a bar. Blue means active, amber means input needed, pink means interrupted and mint means complete.

## Custom Codex alerts

Astra routes completion previews over local Quickshell IPC and ignores automatic chat titles. Focus checks suppress redundant alerts. Omarchy's Do Not Disturb setting applies to the hook when available. Other applications keep their normal notifications.

- On desktops without Omarchy's Codex icon or Material Symbols Rounded, Astra uses text and symbol fallbacks.
- Optional `libnotify` provides `notify-send` for desktop alerts when Astra is unavailable. A notification daemon must be running.
- The 35% chime plays only when `pw-play` and the local ChatGPT notification sound are available.
- On legacy installations with a matching `~/.local/bin/codex-notify.before-astra` backup, uninstall restores the original hook if the symlink still points to this project.

## Tests

Run these checks on a machine with the dependencies installed. The installer test uses temporary homes and substitutes for Hyprland and systemd. The notification test sends no alerts.

```bash
/usr/bin/python3 -B test.py
/usr/bin/python3 -B test_notify.py
/usr/bin/python3 -B test_install.py
```

With Astra running in live mode from this checkout, keep the pointer away from the top-center of the display and run `/usr/bin/python3 -B test_layout.py`. A sample completion appears briefly without playing a sound. The test checks that the card stays 42 pixels tall.
