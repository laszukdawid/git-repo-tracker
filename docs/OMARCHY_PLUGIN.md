# Omarchy Plugin

The Omarchy shell plugin (`laszukdawid.git-repo-tracker`) is a native bar/tray
frontend for [Omarchy](https://omarchy.org/). It lives inside `omarchy-shell`
(Quickshell), follows the active Omarchy theme, font, spacing, motion, and
language live, and uses the headless Go CLI as its single source of truth:

```text
Omarchy bar plugin -> git-repo-tracker-cli -> internal/backend -> monitor/git/scan
```

You do not need to run the Fyne tray app in the background when using this
plugin. Opening **Settings** or **Open full app** from the panel launches
`git-repo-tracker --no-tray`, so no duplicate icon appears in `omarchy.tray`.

## Install

### From the Omarchy Plugin Marketplace / GitHub

Install the CLI backend (no CGO required) and add the companion plugin repo
(`laszukdawid/omarchy-git-repo-tracker`):

```sh
go install github.com/laszukdawid/git-repo-tracker/cmd/git-repo-tracker-cli@latest
omarchy plugin add https://github.com/laszukdawid/omarchy-git-repo-tracker.git --enable
```

Linux releases on GitHub also bundle prebuilt `git-repo-tracker-cli` and
`git-repo-tracker` binaries (`git-repo-tracker_Linux_x86_64.tar.gz`).

### From source (development)

Build the CLI and GUI binaries into `~/.local/bin`, install the plugin into
`~/.config/omarchy/plugins/laszukdawid.git-repo-tracker`, and enable it on the
bar:

```sh
task omarchy:install
task omarchy:enable
```

The widget defaults to the `right` bar section. You can move it anywhere —
including into the tray drawer (`--section tray`) — with `omarchy bar`:

```sh
omarchy bar move laszukdawid.git-repo-tracker --section tray
omarchy bar move laszukdawid.git-repo-tracker --section right
```

## Features & Controls

- **Bar icon**: displays `git-repo-tracker`'s branch silhouette with an optional
  behind-count label and theme-colored status indicator (accent when behind,
  warning dot when dirty, urgent when a repo has errors).
  - **Left-click**: open or close the keyboard-driven panel.
  - **Right-click**: refresh repositories immediately.
  - **Middle-click**: open the full Fyne window (`--no-tray`).
- **Search, filter & sort**: press `/` to search by name, branch, or path;
  switch between **All**, **Behind**, and **Dirty** filters and **Outdated** /
  **A–Z** sorting.
- **Grouped roots & inline details**: repositories are grouped by your
  configured `roots` from `~/.config/git-repo-tracker/config.yaml`. Click a row
  (or press `Space`/`Right`) to expand commit details and working-tree counts.
- **Quick actions**: fast-forward pull (`p`), toggle **Keep fresh** (`f`), open
  with your configured `clickAction` (`Enter`), refresh (`r`), or **Update all**
  (`u`) with an Omarchy desktop notification on completion.
- **Native Omarchy launchers**: `clickAction: terminal` uses
  `omarchy-launch-terminal` (falling back to `xdg-terminal-exec` and
  `x-terminal-emulator`), `clickAction: editor` uses `omarchy-launch-editor`
  (falling back to `code`), and `clickAction: open-folder` uses `xdg-open`.
- **IPC / Keybinding**: summon the panel from Hyprland or a script via
  `omarchy-shell laszukdawid.git-repo-tracker toggle` (also supports `open`,
  `close`, `refresh`, `fetch`, `updateAll`, and `status`).

## Plugin Options

Configure per-widget options in `~/.config/omarchy/shell.json` or via
`omarchy bar set`:

```sh
omarchy bar set laszukdawid.git-repo-tracker showCount false
omarchy bar set laszukdawid.git-repo-tracker autoFetch false
omarchy bar set laszukdawid.git-repo-tracker refreshIntervalSec 60
```

| Option | Default | Description |
|--------|---------|-------------|
| `showCount` | `true` | Show the behind count next to the icon on horizontal bars |
| `autoFetch` | `true` | Allow periodic background `git fetch` on the `fetchIntervalMinutes` schedule from `config.yaml` (respects per-root `autoFetch` and `keepFresh`) |
| `refreshIntervalSec` | `0` | Override local status refresh cadence in seconds (`0` follows `localRefreshSeconds` in `config.yaml`) |
| `cliPath` | `""` | Explicit path to `git-repo-tracker-cli` (overrides `GIT_REPO_TRACKER_CLI` and `~/.local/bin/git-repo-tracker-cli`) |
| `appPath` | `""` | Explicit path to `git-repo-tracker` (overrides `GIT_REPO_TRACKER_APP` and `~/.local/bin/git-repo-tracker`) |

## Development & Verification

```sh
task omarchy:validate   # validate manifest.json against Omarchy's schema
task omarchy:test       # run Node unit tests for Model.js and markup escaping
task omarchy:look       # render a preview screenshot with the current theme
task omarchy:reload     # rebuild, reinstall, and reload running shell plugins
task omarchy:logs       # tail omarchy-shell logs filtered for this plugin
task omarchy:clean      # disable and remove ~/.config/omarchy/plugins/laszukdawid.git-repo-tracker
```
