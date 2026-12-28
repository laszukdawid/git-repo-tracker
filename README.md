# git-repo-tracker

A local git repository monitor for your menu bar, status bar, or terminal. Point it
at directories containing your checkouts (`~/projects`, `~/work`, and others) to see
which repositories are behind `origin`, have uncommitted changes, or failed their
last fetch, and fast-forward outdated repos without opening a terminal per folder.

Background checks run `git fetch` only, so working trees are never touched. Pulls use
`git pull --ff-only`, which means single-repo updates, **Update all**, and automatic
**Keep fresh** pulls never create merge commits or conflicts; dirty or diverged repos
stay untouched and flag themselves instead. Inspired by
[RepoZ](https://github.com/awaescher/RepoZ).

<table>
  <tr>
    <td align="center">
      <img src="docs/media/demo.gif" alt="git-repo-tracker macOS menu-bar popover" width="430"><br>
      <sub>macOS menu-bar popover</sub>
    </td>
    <td align="center">
      <img src="docs/media/omarchy-demo.gif" alt="git-repo-tracker Omarchy native bar plugin" width="375"><br>
      <sub>Omarchy native bar plugin (<a href="https://github.com/laszukdawid/omarchy-git-repo-tracker">omarchy-git-repo-tracker</a>)</sub>
    </td>
  </tr>
</table>

## What it does

- Discovers git repositories recursively under configured roots and groups them into
  collapsible root sections. Walks stop at each `.git` entry and prune folders like
  `node_modules` and `vendor`, so large trees scan in milliseconds.
- Tracks local working-tree state (`git status --porcelain=v2`, default every 30s) and
  remote updates (`git fetch`, default every 30m) through a bounded worker pool. Each
  repo reports commits behind or ahead, incoming line diff size (`+a/-d`), dirty
  state, and fetch or status errors.
- Expands any repository inline to show its full path along with the latest local and
  `origin` commit hash, relative timestamp, and subject.
- Fast-forwards individual repos on demand, updates every outdated checkout with
  **Update all**, or keeps clean repos current automatically with **Keep fresh**
  (per-repo opt-in that fetches and fast-forwards on future refresh cycles, even when
  its root disables `autoFetch`).
- Filters live by repository name or branch, switches between All, Behind, and Dirty
  views, sorts by Outdated or A-Z, and opens any repo in your file manager, terminal,
  editor, or a custom command.
- Paints immediately on startup from an on-disk JSON cache before any git command runs,
  and shells out to your system `git` binary with `GIT_TERMINAL_PROMPT=0` so existing
  SSH keys and credential helpers work without hanging on auth prompts.

## Platforms and integrations

One Go backend drives every frontend, sharing the same YAML config, cache, and git
rules:

| Platform | Frontend | Notes |
| --- | --- | --- |
| macOS | Menu-bar `.app` bundle (`cmd/git-repo-tracker`) | Universal binary, no Dock icon, borderless popover, Settings window, LaunchAgent autostart |
| Linux | AppIndicator tray + Fyne window (`cmd/git-repo-tracker`) | Compact native tray menu of outdated repos plus the full searchable window and XDG autostart |
| Omarchy | Native `omarchy-shell` bar/tray plugin ([`laszukdawid/omarchy-git-repo-tracker`](https://github.com/laszukdawid/omarchy-git-repo-tracker)) | Distributed in its companion repo; follows Omarchy theme/font/language live, keyboard-driven panel, Hyprland IPC, powered by `git-repo-tracker-cli` |
| GNOME Shell | Optional top-panel extension (`integrations/gnome-shell`) | Native GNOME Shell panel menu powered by `git-repo-tracker-cli` |
| Headless / CLI | Standalone binary (`cmd/git-repo-tracker-cli`) | Pure Go (zero CGO) JSON output and actions for scripts or custom status bars |

Because the Omarchy plugin and GNOME Shell extension talk to `git-repo-tracker-cli`
directly, neither requires running the Fyne tray app in the background. On Omarchy,
opening Settings from the panel launches `git-repo-tracker --no-tray` when installed
(avoiding duplicate tray icons) or opens `config.yaml` in your default Omarchy editor.

See [docs/PLATFORM_INTEGRATIONS.md](docs/PLATFORM_INTEGRATIONS.md) for the full
breakdown across desktop environments.

## Install

### macOS (Homebrew)

```sh
brew install --cask laszukdawid/tap/git-repo-tracker
```

Installs the universal `git-repo-tracker.app` bundle into `/Applications` and strips
the Gatekeeper quarantine flag. Launch it once from Spotlight or with
`open -a git-repo-tracker`, then enable **Launch at login** in Settings (`⚙`).

### Linux

Download `git-repo-tracker_Linux_x86_64.tar.gz` from
[GitHub Releases](https://github.com/laszukdawid/git-repo-tracker/releases) (includes
both `git-repo-tracker` and `git-repo-tracker-cli`), or build from source below.

### Omarchy (native plugin)

Install the pure-Go CLI backend (or grab the Linux release tarball above) and add the
companion plugin repo
[`laszukdawid/omarchy-git-repo-tracker`](https://github.com/laszukdawid/omarchy-git-repo-tracker):

```sh
go install github.com/laszukdawid/git-repo-tracker/cmd/git-repo-tracker-cli@latest
omarchy plugin add https://github.com/laszukdawid/omarchy-git-repo-tracker.git --enable
```

Move the widget between bar sections or the tray drawer with
`omarchy bar move laszukdawid.git-repo-tracker --section tray`. See
[docs/OMARCHY_PLUGIN.md](docs/OMARCHY_PLUGIN.md) for keyboard shortcuts, IPC commands,
and per-widget options.

### GNOME Shell

For the optional native GNOME top-panel extension, see
[docs/GNOME_EXTENSION.md](docs/GNOME_EXTENSION.md).

### From source

Requires Go 1.26+ and `git` on `PATH`. Building the Fyne GUI requires a C toolchain
(on Debian/Ubuntu, run `task linux-deps` first); the headless CLI builds with pure Go.

```sh
task run        # run the desktop app directly
task build      # compile ./git-repo-tracker
task cli-build  # compile ~/.local/bin/git-repo-tracker-cli
```

## Usage and configuration

Click a repository row to expand commit details; hover a row (or use keyboard shortcuts
in the Omarchy panel) to **Pull** when behind, toggle **Keep fresh** when synced, or
**Open** the repository. Header controls handle **Update all**, **Settings**, and
filtering or sorting; `Esc` dismisses the popover or panel.

Status indicators across frontends:

- `↓n` / `↑n`: commits behind or ahead of upstream
- `+a/-d`: incoming line diff waiting to be pulled
- Dirty indicator: staged, modified, deleted, or untracked working-tree files
- Error indicator: last `git fetch` or `git status` failure (expand the row for details)

Configuration is hand-editable YAML and can also be changed in Settings (scan roots,
per-root depth and `autoFetch`, refresh intervals, click action, `system`/`light`/`dark`
theme, and launch at login):

- macOS: `~/Library/Application Support/git-repo-tracker/config.yaml`
- Linux: `~/.config/git-repo-tracker/config.yaml`

On first launch, a starter config is created with `~/projects` if that directory
exists. See [docs/CONFIGURATION.md](docs/CONFIGURATION.md) for every field, custom
open commands, cache paths, and environment variables (`GIT_REPO_TRACKER_CONFIG`,
`GIT_REPO_TRACKER_CACHE`).

## Architecture and development

Every frontend sits on one Go backend (`internal/backend`, `internal/monitor`,
`internal/git`, `internal/scan`, `internal/config`). State flows one way: discover,
refresh through a bounded worker pool, persist an atomic JSON cache, and notify the
frontend. Frontends only render snapshots and request actions.

```text
macOS / Linux Fyne App (cmd/git-repo-tracker) ──┐
                                                ├──▶ internal/backend ──▶ monitor ──▶ git / scan
Omarchy Plugin / GNOME Ext / Scripts ──▶ CLI ───┘
                             (cmd/git-repo-tracker-cli)
```

`git-repo-tracker-cli` compiles with `CGO_ENABLED=0` and speaks JSON, so you can also
wire it into custom status bars or shell scripts:

```sh
git-repo-tracker-cli status --json                      # instant cached snapshot
git-repo-tracker-cli status --refresh --json            # rescan and refresh local status
git-repo-tracker-cli status --refresh --fetch --json    # include remote git fetch
git-repo-tracker-cli update-all --json                  # fetch and fast-forward behind repos
```

Common development commands (via [Task](https://taskfile.dev)):

```sh
task check                                    # gofmt, go vet, and go test ./...
go test -race ./...                           # race detector (for monitor/concurrency work)
task omarchy:install && task omarchy:enable   # install local Omarchy plugin checkout
task omarchy:reload                           # rebuild and reload running Omarchy plugin
task gnome:restart                            # rebuild and reload local GNOME extension
task docs                                     # preview MkDocs site at http://localhost:8000
```

## Documentation

- [Documentation site](https://laszukdawid.github.io/git-repo-tracker/) (GitHub Pages)
- [Configuration reference](docs/CONFIGURATION.md): YAML fields, custom commands, cache, and environment variables
- [Platform integrations](docs/PLATFORM_INTEGRATIONS.md): how macOS, Linux, Omarchy, and GNOME frontends split responsibilities
- [Omarchy plugin guide](docs/OMARCHY_PLUGIN.md) and companion repo [`laszukdawid/omarchy-git-repo-tracker`](https://github.com/laszukdawid/omarchy-git-repo-tracker)
- [GNOME Shell extension](docs/GNOME_EXTENSION.md): setup and development workflow
- [Architecture](docs/ARCHITECTURE.md): layering, concurrency, caching, and Fyne/cgo internals
- [Contributing](CONTRIBUTING.md) and [Developer FAQ](docs/DEVELOPER_FAQ.md)

## License

[MIT](LICENSE) © Dawid Laszuk
