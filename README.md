# Astra Island for macOS

A Swift menu bar app that shows local Codex activity around a MacBook’s camera. The compact view fits inside the display’s top inset. Hover to expand the panel, including in fullscreen Spaces. The island hides when idle or when the built-in screen is unavailable.

This branch is independent of the [Omarchy version on main](https://github.com/DistortR/Astra-Island/tree/main). Only the files in `macOS/` are needed to build the Mac app. The root shell installer and Python files are Linux-only.

## Build and open

Use the macOS 26 SDK with Swift 6.2 or newer. The local build targets macOS 14 and newer on the build machine’s architecture. macOS 26 adds native Liquid Glass when Reduce Transparency is off. Reduce Motion disables the spin.

```sh
cd macOS
./build.sh
open ".build/Astra Island.app"
```

The app is signed locally for testing. Move it to Applications before enabling **Launch at login** from the menu bar. The app never edits your Codex configuration. During the build, Astra copies the Codex glyph from the installed cloud-environment plugin if available. Other builds use a terminal symbol.

## Use the island

- Select **Preview five states** in the menu bar to try sample cards without contacting Codex. Use the arrows or scroll across the top to switch cards. Choose **Return to live activity** when finished.
- Hover to see progress, recent activity and the latest update. Progress uses completed plan steps or numbered milestones. A timer and LIVE replace percentages when the total is unknown.
- Click to type and press Enter to steer the selected active turn. For a pending question, choose a suggested answer or enter your own. A second click within 3.5 seconds confirms Stop. Escape collapses the panel.
- A completed turn remains visible for 15 seconds or while hovered. Completion means Codex replied. Check the reply for the actual outcome.
- **Pause** hides the panel. Use it before screen sharing if project names, questions or summaries are private. Text filtering is best effort. Standard permission requests stay in Codex.

## Which chats support controls?

Astra reads local session logs under `$CODEX_HOME/sessions`, defaulting to `~/.codex/sessions`. Both desktop and CLI chats can appear. The panel only enables controls if the server at `$CODEX_HOME/app-server-control/app-server-control.sock` confirms the exact active thread and turn. It rechecks on expansion and periodically while open. Disconnected chats keep showing progress. Unconfirmed actions are never replayed.

On the Mac used for development, the desktop app used a private connection. Its chats appeared read-only. Independent CLI sessions can also be read-only. Starting another server does not transfer an existing turn. For new CLI chats, use the same local server for the terminal and Astra. If no server is running, start one in a separate terminal with the installed Codex CLI.

```sh
codex app-server --listen unix://
```

In another terminal, connect the CLI to that server.

```sh
codex --remote unix://
```

The app-server interface is experimental. When a question arrives after the turn ends, answer in Codex. The optional English “Implement this plan?” picker requires a Homebrew tmux default server and a verified foreground Codex pane. Review the plan there before answering. If the menu or pane changes, use the terminal.

## Checks and removal

Run from `macOS/`. Server tests start an isolated local Codex server with a temporary home. Screen tests move the pointer over demo windows and restore it afterward. The fullscreen check briefly enters and leaves a test Space.

```sh
./test.sh
./test.sh --server --screen --fullscreen
```

To remove Astra, turn off **Launch at login**, quit from the menu bar, and remove the app bundle. Your Codex chats and settings stay in place.
