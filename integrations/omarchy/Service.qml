import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Owns all subprocess and file-watch interaction with git-repo-tracker-cli and
// the optional git-repo-tracker Fyne GUI. Every command passes argv vectors so
// repository paths and branch names never pass through shell interpolation.
Item {
  id: root

  property var settings: ({})
  property bool panelOpen: false
  property var strings: null

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string xdgConfigHome: Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
  readonly property string xdgCacheHome: Quickshell.env("XDG_CACHE_HOME") || (homeDir + "/.cache")

  property string cliPath: ""
  property string appPath: ""
  property bool cliChecked: false
  readonly property bool cliInstalled: cliPath !== ""
  readonly property bool appInstalled: appPath !== ""

  property bool loading: true
  property bool refreshing: false
  property bool updatingAll: false
  property var repos: []
  property var roots: []
  property int total: 0
  property int behind: 0
  property int dirtyCount: 0
  property int errorCount: 0
  property int configLocalRefreshSec: 30
  property int configFetchIntervalMin: 30
  property string configPath: Quickshell.env("GIT_REPO_TRACKER_CONFIG") || (xdgConfigHome + "/git-repo-tracker/config.yaml")
  property string cachePath: Quickshell.env("GIT_REPO_TRACKER_CACHE") || (xdgCacheHome + "/git-repo-tracker/state.json")
  property string lastError: ""
  property string actionStatus: ""
  property double lastUpdatedMs: 0

  // Per-path state maps (reassigned on change so QML bindings update).
  property var detailsByPath: ({})
  property var pullingPaths: ({})
  property string _activePullPath: ""
  property var _pullQueue: []
  property string _activeDetailPath: ""
  property string _pendingDetailPath: ""
  property string _activeKeepFreshPath: ""

  property bool _queuedStatus: false
  property bool _queuedRefresh: false
  property bool _queuedFetch: false
  property bool _didInitialRefresh: false
  property bool _activeStatusMutatesCache: false
  property double _ignoreCacheEventsUntilMs: 0

  readonly property bool autoFetchEnabled: boolSetting("autoFetch", true)
  readonly property int refreshOverrideSec: intSetting("refreshIntervalSec", 0, 0, 3600)
  readonly property int effectiveLocalRefreshSec: refreshOverrideSec > 0
    ? Math.max(5, refreshOverrideSec)
    : Model.clampInt(configLocalRefreshSec, 5, 3600, 30)
  readonly property int effectiveFetchIntervalMin: Model.clampInt(configFetchIntervalMin, 1, 1440, 30)

  function tr(key, fallback) {
    if (!strings) return fallback
    var v = strings.t(key)
    return v === key ? fallback : v
  }

  function tn(key, count, one, other) {
    if (!strings) return count === 1 ? one : other
    var v = strings.tn(key, count)
    return v === key ? (count === 1 ? one : other) : v
  }

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function boolSetting(name, fallback) {
    var v = setting(name, fallback)
    if (typeof v === "boolean") return v
    if (typeof v === "string") return v.toLowerCase() !== "false" && v !== "0"
    return !!fallback
  }

  function intSetting(name, fallback, min, max) {
    return Model.clampInt(setting(name, fallback), min, max, fallback)
  }

  function showActionStatus(msg) {
    actionStatus = Model.clampString(msg, 180)
    if (actionStatus !== "") actionStatusTimer.restart()
  }

  function resolveBinaries() {
    if (resolveProc.running) return
    var configuredCli = String(setting("cliPath", "") || "").trim()
    var envCli = String(Quickshell.env("GIT_REPO_TRACKER_CLI") || "").trim()
    var configuredApp = String(setting("appPath", "") || "").trim()
    var envApp = String(Quickshell.env("GIT_REPO_TRACKER_APP") || "").trim()
    resolveProc.command = [
      "bash", "-c",
      'find_bin() { ' +
        'for c in "$1" "$2" "$HOME/.local/bin/$3" "$(command -v "$3" 2>/dev/null)"; do ' +
          '[ -n "$c" ] && [ -x "$c" ] && { printf "%s\\n" "$c"; return 0; }; ' +
        'done; printf "\\n"; ' +
      '}; ' +
      'find_bin "$1" "$2" "git-repo-tracker-cli"; ' +
      'find_bin "$3" "$4" "git-repo-tracker"',
      "resolve",
      configuredCli, envCli, configuredApp, envApp
    ]
    resolveProc.running = true
  }

  function requestStatus(withRefresh, withFetch) {
    if (!cliInstalled) {
      if (!cliChecked) resolveBinaries()
      return
    }
    if (statusProc.running) {
      _queuedStatus = true
      if (withRefresh) _queuedRefresh = true
      if (withFetch) _queuedFetch = true
      return
    }
    var args = [cliPath, "status", "--json"]
    var mutatesCache = withRefresh === true || withFetch === true
    if (mutatesCache) args.push("--refresh")
    if (withFetch) args.push("--fetch")
    _activeStatusMutatesCache = mutatesCache
    refreshing = true
    statusProc.command = args
    statusProc.running = true
  }

  function refresh(withFetch) {
    if (!cliInstalled) {
      resolveBinaries()
      return
    }
    lastError = ""
    requestStatus(true, withFetch === true)
  }

  function applyStatus(raw) {
    var parsed = Model.parseStatus(raw)
    if (!parsed.ok) {
      lastError = tr("error.parseStatus", "Failed to parse repository status")
      loading = false
      return
    }
    var reposChanged = !Model.reposEqual(repos, parsed.repos)
    var rootsChanged = !Model.rootsEqual(roots, parsed.roots)
    if (reposChanged) repos = parsed.repos
    if (rootsChanged) roots = parsed.roots
    total = parsed.total
    behind = parsed.behind
    dirtyCount = parsed.dirty
    errorCount = parsed.errors
    configLocalRefreshSec = parsed.localRefreshSeconds
    configFetchIntervalMin = parsed.fetchIntervalMinutes
    if (parsed.configPath !== "") configPath = parsed.configPath
    if (parsed.cachePath !== "") cachePath = parsed.cachePath
    lastError = ""
    loading = false
    if (reposChanged || rootsChanged || lastUpdatedMs === 0) {
      lastUpdatedMs = Date.now()
    }
    if (reposChanged) {
      pruneDetails(parsed.repos)
    }

    if (!_didInitialRefresh && parsed.total === 0) {
      _didInitialRefresh = true
      requestStatus(true, false)
    } else {
      _didInitialRefresh = true
    }
  }

  function pruneDetails(liveRepos) {
    var live = {}
    for (var i = 0; i < liveRepos.length; i++) live[liveRepos[i].path] = true
    var next = {}
    var changed = false
    for (var path in detailsByPath) {
      if (live[path]) next[path] = detailsByPath[path]
      else changed = true
    }
    if (changed) detailsByPath = next
  }

  function invalidateDetail(path) {
    if (!path || !detailsByPath[path]) return
    var next = {}
    for (var k in detailsByPath) {
      if (k !== path) next[k] = detailsByPath[k]
    }
    detailsByPath = next
  }

  function ensureDetails(path) {
    if (!cliInstalled || !path) return
    var current = detailsByPath[path]
    if (current && (current.loading || current.detail)) return
    setDetailState(path, { loading: true, detail: null, error: "" })
    if (detailsProc.running) {
      if (_pendingDetailPath !== "" && _pendingDetailPath !== path) {
        invalidateDetail(_pendingDetailPath)
      }
      _pendingDetailPath = path
      return
    }
    startDetailFetch(path)
  }

  function startDetailFetch(path) {
    _activeDetailPath = path
    detailsProc.command = [cliPath, "details", path]
    detailsProc.running = true
  }

  function setDetailState(path, stateObj) {
    var next = {}
    for (var k in detailsByPath) next[k] = detailsByPath[k]
    next[path] = stateObj
    detailsByPath = next
  }

  function setPulling(path, active) {
    var next = {}
    for (var k in pullingPaths) next[k] = pullingPaths[k]
    if (active) next[path] = true
    else delete next[path]
    pullingPaths = next
  }

  function isPulling(path) {
    return pullingPaths[path] === true
  }

  function pullRepo(path) {
    if (!cliInstalled || !path || isPulling(path)) return
    lastError = ""
    setPulling(path, true)
    invalidateDetail(path)
    if (pullProc.running) {
      if (_pullQueue.indexOf(path) === -1) _pullQueue.push(path)
      return
    }
    startPull(path)
  }

  function startPull(path) {
    _activePullPath = path
    pullProc.command = [cliPath, "pull", path]
    pullProc.running = true
  }

  function toggleKeepFresh(path) {
    if (!cliInstalled || !path || keepFreshProc.running) return
    lastError = ""
    _activeKeepFreshPath = path
    keepFreshProc.command = [cliPath, "keep-fresh", "--json", path, "toggle"]
    keepFreshProc.running = true
  }

  function updateAll() {
    if (!cliInstalled || updatingAll || updateAllProc.running) return
    lastError = ""
    updatingAll = true
    updateAllProc.command = [cliPath, "update-all", "--json"]
    updateAllProc.running = true
  }

  function openRepo(path) {
    if (!cliInstalled || !path) return
    Util.execArgv([cliPath, "open", String(path)])
  }

  function openSettings() {
    if (appInstalled) {
      Util.execArgv([appPath, "--settings", "--no-tray"])
      return
    }
    openConfig()
  }

  function openFullApp() {
    if (!appInstalled) return
    Util.execArgv([appPath, "--no-tray"])
  }

  function openConfig() {
    if (!configPath) return
    Util.execArgv(["omarchy-launch-editor", configPath])
  }

  function sendNotification(summary, urgent) {
    var argv = ["omarchy-notification-send"]
    if (urgent) argv.push("-u", "critical")
    argv.push(Model.plainText(tr("title", "Git Repo Tracker"), 80), Model.notificationBody(summary))
    Util.execArgv(argv)
  }

  Component.onCompleted: resolveBinaries()

  onPanelOpenChanged: {
    if (panelOpen) {
      if (!cliInstalled) resolveBinaries()
      else requestStatus(true, false)
    }
  }

  // Watch state.json so updates made by the Fyne app or another CLI invocation
  // appear immediately without waiting for the local poll timer.
  FileView {
    id: cacheWatcher
    path: root.cachePath
    watchChanges: true
    preload: false
    printErrors: false
    onFileChanged: {
      if (statusProc.running || updateAllProc.running || pullProc.running || Date.now() < root._ignoreCacheEventsUntilMs) {
        return
      }
      cacheDebounce.restart()
    }
  }

  // Watch config.yaml so changes saved from Settings or an editor rescan right away.
  FileView {
    id: configWatcher
    path: root.configPath
    watchChanges: true
    preload: false
    printErrors: false
    onFileChanged: configDebounce.restart()
  }

  Timer {
    id: cacheDebounce
    interval: 350
    repeat: false
    onTriggered: root.requestStatus(false, false)
  }

  Timer {
    id: configDebounce
    interval: 400
    repeat: false
    onTriggered: root.requestStatus(true, false)
  }

  Timer {
    id: localRefreshTimer
    interval: root.effectiveLocalRefreshSec * 1000
    repeat: true
    running: root.cliInstalled
    onTriggered: root.requestStatus(true, false)
  }

  Timer {
    id: remoteFetchTimer
    interval: root.effectiveFetchIntervalMin * 60 * 1000
    repeat: true
    running: root.cliInstalled && root.autoFetchEnabled
    onTriggered: root.requestStatus(true, true)
  }

  Timer {
    id: actionStatusTimer
    interval: 4000
    repeat: false
    onTriggered: root.actionStatus = ""
  }

  Process {
    id: resolveProc
    running: false
    stdout: StdioCollector { id: resolveStdout; waitForEnd: true }
    onExited: {
      var lines = String(resolveStdout.text || "").split("\n")
      root.cliPath = String(lines[0] || "").trim()
      root.appPath = String(lines[1] || "").trim()
      root.cliChecked = true
      if (root.cliInstalled) {
        root.lastError = ""
        root.requestStatus(false, false)
      } else {
        root.loading = false
      }
    }
  }

  Process {
    id: statusProc
    running: false
    stdout: StdioCollector { id: statusStdout; waitForEnd: true }
    stderr: StdioCollector { id: statusStderr; waitForEnd: true }
    onExited: function(exitCode) {
      root.refreshing = false
      if (root._activeStatusMutatesCache) {
        root._activeStatusMutatesCache = false
        root._ignoreCacheEventsUntilMs = Date.now() + 1500
        cacheDebounce.stop()
      }
      var out = String(statusStdout.text || "")
      var err = String(statusStderr.text || "").trim()
      if (exitCode === 0) {
        root.applyStatus(out)
      } else {
        root.loading = false
        root.lastError = Model.clampString(err || root.tr("error.statusFailed", "Status command failed"), 180)
      }
      if (root._queuedStatus) {
        var r = root._queuedRefresh
        var f = root._queuedFetch
        root._queuedStatus = false
        root._queuedRefresh = false
        root._queuedFetch = false
        root.requestStatus(r, f)
      }
    }
  }

  Process {
    id: detailsProc
    running: false
    stdout: StdioCollector { id: detailsStdout; waitForEnd: true }
    stderr: StdioCollector { id: detailsStderr; waitForEnd: true }
    onExited: function(exitCode) {
      var path = root._activeDetailPath
      root._activeDetailPath = ""
      var out = String(detailsStdout.text || "")
      var err = String(detailsStderr.text || "").trim()
      if (path !== "") {
        var parsed = exitCode === 0 ? Model.parseDetails(out) : null
        if (parsed) {
          root.setDetailState(path, { loading: false, detail: parsed, error: "" })
        } else {
          root.setDetailState(path, {
            loading: false,
            detail: null,
            error: Model.clampString(err || root.tr("detail.loadFailed", "Failed to load details"), 180)
          })
        }
      }
      if (root._pendingDetailPath !== "") {
        var next = root._pendingDetailPath
        root._pendingDetailPath = ""
        root.startDetailFetch(next)
      }
    }
  }

  Process {
    id: pullProc
    running: false
    stdout: StdioCollector { id: pullStdout; waitForEnd: true }
    stderr: StdioCollector { id: pullStderr; waitForEnd: true }
    onExited: function(exitCode) {
      root._ignoreCacheEventsUntilMs = Date.now() + 1500
      cacheDebounce.stop()
      var path = root._activePullPath
      root._activePullPath = ""
      if (path !== "") root.setPulling(path, false)
      var err = String(pullStderr.text || pullStdout.text || "").trim()
      if (exitCode !== 0 && err !== "") {
        root.lastError = Model.clampString(root.tr("error.pullFailed", "Pull failed: %1").replace("%1", err), 200)
      }
      if (root._pullQueue.length > 0) {
        var next = root._pullQueue.shift()
        root.startPull(next)
      } else {
        root.requestStatus(true, false)
      }
    }
  }

  Process {
    id: keepFreshProc
    running: false
    stdout: StdioCollector { id: keepFreshStdout; waitForEnd: true }
    stderr: StdioCollector { id: keepFreshStderr; waitForEnd: true }
    onExited: function(exitCode) {
      var path = root._activeKeepFreshPath
      root._activeKeepFreshPath = ""
      if (exitCode !== 0) {
        var err = String(keepFreshStderr.text || keepFreshStdout.text || "").trim()
        root.lastError = Model.clampString(root.tr("error.keepFreshFailed", "Keep-fresh toggle failed: %1").replace("%1", err), 200)
        return
      }
      var enabled = false
      try {
        var doc = JSON.parse(String(keepFreshStdout.text || "{}"))
        enabled = doc.keepFresh === true
      } catch (e) {}
      root.requestStatus(false, enabled && root.autoFetchEnabled)
    }
  }

  Process {
    id: updateAllProc
    running: false
    stdout: StdioCollector { id: updateAllStdout; waitForEnd: true }
    stderr: StdioCollector { id: updateAllStderr; waitForEnd: true }
    onExited: function(exitCode) {
      root.updatingAll = false
      root._ignoreCacheEventsUntilMs = Date.now() + 1500
      cacheDebounce.stop()
      var out = String(updateAllStdout.text || "")
      var err = String(updateAllStderr.text || "").trim()
      var summary = Model.formatUpdateAllSummary(
        exitCode === 0,
        out,
        err,
        function(k, fb) { return root.tr(k, fb) },
        function(k, n, one, other) { return root.tn(k, n, one, other) },
        function(v) { return Commons.I18n.formatNumber(v) }
      )
      root.showActionStatus(summary)
      root.sendNotification(summary, exitCode !== 0)
      root.detailsByPath = ({})
      root.requestStatus(true, false)
    }
  }
}
