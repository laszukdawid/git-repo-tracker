var MAX_STATUS_BYTES = 4 * 1024 * 1024
var MAX_REPOS = 2000
var MAX_TEXT_LEN = 240

function clampString(value, maxLen) {
  var limit = maxLen > 0 ? maxLen : MAX_TEXT_LEN
  var text = String(value === undefined || value === null ? "" : value)
  if (text.length <= limit) return text
  return text.slice(0, Math.max(0, limit - 1)) + "…"
}

// Neutralize markup before passing dynamic text to Omarchy-owned sinks
// (bar tooltips, desktop notifications) whose Text.AutoText or markup
// interpretation the plugin cannot disable directly.
function plainText(value, maxLen) {
  var safe = clampString(value, maxLen)
  return safe
    .replace(/[\r\n\t]+/g, " ")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .trim()
}

function clampInt(value, min, max, fallback) {
  var n = parseInt(String(value), 10)
  if (!isFinite(n)) return fallback
  if (n < min) return min
  if (n > max) return max
  return n
}

function defaultStatus() {
  return {
    ok: true,
    generatedAt: "",
    total: 0,
    behind: 0,
    dirty: 0,
    errors: 0,
    fetchIntervalMinutes: 30,
    localRefreshSeconds: 30,
    configPath: "",
    cachePath: "",
    roots: [],
    repos: []
  }
}

function repoFieldsEqual(a, b) {
  if (a === b) return true
  if (!a || !b) return false
  return a.path === b.path &&
    a.name === b.name &&
    a.branch === b.branch &&
    a.upstream === b.upstream &&
    a.detached === b.detached &&
    a.ahead === b.ahead &&
    a.behind === b.behind &&
    a.staged === b.staged &&
    a.modified === b.modified &&
    a.deleted === b.deleted &&
    a.untracked === b.untracked &&
    a.linesAdded === b.linesAdded &&
    a.linesDeleted === b.linesDeleted &&
    a.dirty === b.dirty &&
    a.err === b.err &&
    a.fetchErr === b.fetchErr &&
    a.keepFresh === b.keepFresh
}

function reposEqual(a, b) {
  if (a === b) return true
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false
  for (var i = 0; i < a.length; i++) {
    if (!repoFieldsEqual(a[i], b[i])) return false
  }
  return true
}

function rootsEqual(a, b) {
  if (a === b) return true
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false
  for (var i = 0; i < a.length; i++) {
    var ra = a[i]
    var rb = b[i]
    if (!ra || !rb) return false
    if (ra.path !== rb.path || ra.expanded !== rb.expanded || ra.depth !== rb.depth || ra.autoFetch !== rb.autoFetch) {
      return false
    }
  }
  return true
}

function pruneCollapsedGroups(collapsedMap, repos, roots, homeDir) {
  var src = collapsedMap || {}
  var liveGroups = groupRepos(repos, roots, { homeDir: homeDir || "" })
  var live = {}
  for (var i = 0; i < liveGroups.length; i++) {
    live[liveGroups[i].name] = true
  }
  var next = {}
  var changed = false
  for (var k in src) {
    if (src[k] === true && live[k]) {
      next[k] = true
    } else {
      changed = true
    }
  }
  return { map: next, changed: changed }
}

function normalizeRepo(raw) {
  if (!raw || typeof raw !== "object") return null
  var path = clampString(raw.path, 512).trim()
  if (path === "") return null
  return {
    path: path,
    name: clampString(raw.name || basename(path), 160),
    branch: clampString(raw.branch, 160),
    upstream: clampString(raw.upstream, 160),
    detached: raw.detached === true,
    ahead: clampInt(raw.ahead, 0, 1000000, 0),
    behind: clampInt(raw.behind, 0, 1000000, 0),
    staged: clampInt(raw.staged, 0, 1000000, 0),
    modified: clampInt(raw.modified, 0, 1000000, 0),
    deleted: clampInt(raw.deleted, 0, 1000000, 0),
    untracked: clampInt(raw.untracked, 0, 1000000, 0),
    linesAdded: clampInt(raw.linesAdded, 0, 10000000, 0),
    linesDeleted: clampInt(raw.linesDeleted, 0, 10000000, 0),
    dirty: raw.dirty === true,
    lastLocal: clampString(raw.lastLocal, 64),
    lastFetch: clampString(raw.lastFetch, 64),
    err: clampString(raw.err, 320),
    fetchErr: clampString(raw.fetchErr, 320),
    keepFresh: raw.keepFresh === true
  }
}

function normalizeRoot(raw) {
  if (!raw || typeof raw !== "object") return null
  var display = clampString(raw.path, 512).trim()
  var expanded = clampString(raw.expanded, 512).trim()
  if (display === "" && expanded === "") return null
  return {
    path: display || expanded,
    expanded: expanded || display,
    depth: clampInt(raw.depth, 0, 100, 5),
    autoFetch: raw.autoFetch === true
  }
}

function parseStatus(raw) {
  var text = String(raw || "")
  if (text.trim() === "") return defaultStatus()
  if (text.length > MAX_STATUS_BYTES) {
    var oversized = defaultStatus()
    oversized.ok = false
    oversized.error = "Status output exceeded size limit"
    return oversized
  }
  try {
    var parsed = JSON.parse(text)
    if (!parsed || typeof parsed !== "object") {
      var bad = defaultStatus()
      bad.ok = false
      bad.error = "Invalid status JSON"
      return bad
    }
    var out = defaultStatus()
    out.generatedAt = clampString(parsed.generatedAt, 64)
    out.fetchIntervalMinutes = clampInt(parsed.fetchIntervalMinutes, 1, 1440, 30)
    out.localRefreshSeconds = clampInt(parsed.localRefreshSeconds, 5, 3600, 30)
    out.configPath = clampString(parsed.configPath, 512)
    out.cachePath = clampString(parsed.cachePath, 512)

    var rawRoots = Array.isArray(parsed.roots) ? parsed.roots : []
    for (var ri = 0; ri < rawRoots.length && ri < 128; ri++) {
      var rt = normalizeRoot(rawRoots[ri])
      if (rt) out.roots.push(rt)
    }

    var rawRepos = Array.isArray(parsed.repos) ? parsed.repos : []
    var behindCount = 0
    var dirtyCount = 0
    var errorCount = 0
    for (var i = 0; i < rawRepos.length && out.repos.length < MAX_REPOS; i++) {
      var repo = normalizeRepo(rawRepos[i])
      if (!repo) continue
      out.repos.push(repo)
      if (repo.behind > 0) behindCount++
      if (repo.dirty) dirtyCount++
      if (repo.err !== "" || repo.fetchErr !== "") errorCount++
    }
    out.total = out.repos.length
    out.behind = behindCount
    out.dirty = dirtyCount
    out.errors = errorCount
    return out
  } catch (e) {
    var failed = defaultStatus()
    failed.ok = false
    failed.error = "Failed to parse status JSON"
    return failed
  }
}

function parseDetails(raw) {
  var text = String(raw || "").trim()
  if (text === "" || text.length > 65536) return null
  try {
    var d = JSON.parse(text)
    if (!d || typeof d !== "object") return null
    return {
      path: clampString(d.path, 512),
      originRef: clampString(d.originRef, 160),
      localHash: clampString(d.localHash, 40),
      localTime: clampString(d.localTime, 64),
      localMsg: clampString(d.localMsg, 240),
      originHash: clampString(d.originHash, 40),
      originTime: clampString(d.originTime, 64),
      originMsg: clampString(d.originMsg, 240)
    }
  } catch (e) {
    return null
  }
}

function parseUpdateAll(raw) {
  var text = String(raw || "").trim()
  if (text === "" || text.length > 262144) return null
  try {
    var doc = JSON.parse(text)
    if (!doc || typeof doc !== "object") return null
    var updated = clampInt(doc.updated, 0, 100000, 0)
    var failed = Array.isArray(doc.failed) ? doc.failed : []
    return { updated: updated, failedCount: failed.length, failed: failed }
  } catch (e) {
    return null
  }
}

function basename(path) {
  var s = String(path || "").replace(/\/+$/, "")
  var idx = s.lastIndexOf("/")
  return idx >= 0 ? s.slice(idx + 1) : s
}

function dirname(path) {
  var s = String(path || "").replace(/\/+$/, "")
  var idx = s.lastIndexOf("/")
  if (idx <= 0) return s || "/"
  return s.slice(0, idx)
}

function collapseHome(path, homeDir) {
  var p = String(path || "")
  var home = String(homeDir || "").replace(/\/+$/, "")
  if (home === "") return p
  if (p === home) return "~"
  if (p.indexOf(home + "/") === 0) return "~" + p.slice(home.length)
  return p
}

function repoHasError(repo) {
  return !!repo && (String(repo.err || "") !== "" || String(repo.fetchErr || "") !== "")
}

function repoErrorMessage(repo) {
  if (!repo) return ""
  if (repo.fetchErr) return "Fetch error: " + repo.fetchErr
  if (repo.err) return "Status error: " + repo.err
  return ""
}

function repoStatusKind(repo) {
  if (repoHasError(repo)) return "error"
  if (repo && repo.dirty) return "dirty"
  if (repo && repo.behind > 0) return "behind"
  return "synced"
}

function dirtyBreakdown(repo) {
  if (!repo) return ""
  var parts = []
  if (repo.staged > 0) parts.push("+" + repo.staged)
  if (repo.modified > 0) parts.push("~" + repo.modified)
  if (repo.deleted > 0) parts.push("-" + repo.deleted)
  if (repo.untracked > 0) parts.push("?" + repo.untracked)
  return parts.join(" ")
}

function formatBadgeCount(count) {
  var n = clampInt(count, 0, 1000000, 0)
  if (n <= 0) return ""
  return n > 99 ? "99+" : String(n)
}

function sortRepos(repos, sortMode) {
  var list = Array.isArray(repos) ? repos.slice() : []
  list.sort(function(a, b) {
    var ae = repoHasError(a) ? 1 : 0
    var be = repoHasError(b) ? 1 : 0
    if (ae !== be) return be - ae
    if (sortMode !== "name" && (a.behind || 0) !== (b.behind || 0)) {
      return (b.behind || 0) - (a.behind || 0)
    }
    var an = String(a.name || "").toLowerCase()
    var bn = String(b.name || "").toLowerCase()
    if (an < bn) return -1
    if (an > bn) return 1
    return String(a.path || "").localeCompare(String(b.path || ""))
  })
  return list
}

function groupRepos(repos, roots, options) {
  var opts = options || {}
  var query = String(opts.query || "").trim().toLowerCase()
  var filterMode = String(opts.filterMode || "all")
  var sortMode = String(opts.sortMode || "behind")
  var homeDir = String(opts.homeDir || "")

  var configured = Array.isArray(roots) ? roots : []
  function groupOf(repoPath) {
    var best = -1
    for (var i = 0; i < configured.length; i++) {
      var pfx = String(configured[i].expanded || "").replace(/\/+$/, "")
      if (pfx === "") continue
      if (repoPath === pfx || repoPath.indexOf(pfx + "/") === 0) {
        if (best === -1 || pfx.length > String(configured[best].expanded || "").replace(/\/+$/, "").length) {
          best = i
        }
      }
    }
    if (best >= 0) return configured[best].path || collapseHome(configured[best].expanded, homeDir)
    return collapseHome(dirname(repoPath), homeDir)
  }

  var buckets = {}
  var order = []
  var seen = {}
  for (var ci = 0; ci < configured.length; ci++) {
    var display = configured[ci].path || collapseHome(configured[ci].expanded, homeDir)
    if (display && !seen[display]) {
      seen[display] = true
      order.push(display)
    }
  }

  var list = Array.isArray(repos) ? repos : []
  for (var r = 0; r < list.length; r++) {
    var repo = list[r]
    if (!repo) continue
    if (filterMode === "behind" && !(repo.behind > 0)) continue
    if (filterMode === "dirty" && !repo.dirty) continue
    if (query !== "") {
      var hay = (String(repo.name || "") + " " + String(repo.branch || "") + " " + String(repo.path || "")).toLowerCase()
      if (hay.indexOf(query) === -1) continue
    }
    var key = groupOf(repo.path)
    if (!seen[key]) {
      seen[key] = true
      order.push(key)
    }
    if (!buckets[key]) buckets[key] = []
    buckets[key].push(repo)
  }

  var groups = []
  for (var oi = 0; oi < order.length; oi++) {
    var name = order[oi]
    var items = buckets[name]
    if (!items || items.length === 0) continue
    var sorted = sortRepos(items, sortMode)
    var behind = 0
    var dirty = 0
    var errors = 0
    for (var j = 0; j < sorted.length; j++) {
      if (sorted[j].behind > 0) behind++
      if (sorted[j].dirty) dirty++
      if (repoHasError(sorted[j])) errors++
    }
    groups.push({
      name: name,
      repos: sorted,
      count: sorted.length,
      behind: behind,
      dirty: dirty,
      errors: errors
    })
  }
  return groups
}

function flattenGroups(groups, collapsedMap) {
  var collapsed = collapsedMap || {}
  var rows = []
  var list = Array.isArray(groups) ? groups : []
  for (var i = 0; i < list.length; i++) {
    var g = list[i]
    var isCollapsed = collapsed[g.name] === true
    rows.push({ kind: "group", key: "group:" + g.name, group: g, collapsed: isCollapsed })
    if (!isCollapsed) {
      for (var j = 0; j < g.repos.length; j++) {
        rows.push({ kind: "repo", key: "repo:" + g.repos[j].path, repo: g.repos[j], groupName: g.name })
      }
    }
  }
  return rows
}

function relativeTime(isoString, nowMs, tr, fmt) {
  var t = typeof tr === "function" ? tr : function(_k, fallback) { return fallback }
  var f = typeof fmt === "function" ? fmt : function(v) { return String(v) }
  if (!isoString) return t("time.unknown", "unknown")
  var date = new Date(isoString)
  if (isNaN(date.getTime()) || date.getUTCFullYear() <= 1) return t("time.unknown", "unknown")
  var now = nowMs === undefined || nowMs === null ? Date.now() : Number(nowMs)
  var diffSec = Math.max(0, Math.floor((now - date.getTime()) / 1000))
  if (diffSec < 60) return t("time.justNow", "just now")
  var mins = Math.floor(diffSec / 60)
  if (mins < 60) return t("time.minutesAgo", "%1m ago").replace("%1", f(mins))
  var hours = Math.floor(mins / 60)
  if (hours < 24) return t("time.hoursAgo", "%1h ago").replace("%1", f(hours))
  var days = Math.floor(hours / 24)
  if (days < 7) return t("time.daysAgo", "%1d ago").replace("%1", f(days))
  return date.toISOString().slice(0, 10)
}

function tooltipText(state, tr, tn, fmt) {
  var t = typeof tr === "function" ? tr : function(_k, fallback) { return fallback }
  var plural = typeof tn === "function" ? tn : function(_k, n, one, other) { return n === 1 ? one : other }
  var f = typeof fmt === "function" ? fmt : function(v) { return String(v) }
  var title = t("title", "Git Repo Tracker")
  if (!state) return plainText(title)
  if (!state.cliInstalled) return plainText(title + " · " + t("tooltip.missingCli", "git-repo-tracker-cli not found"))
  if (state.loading && state.total === 0) return plainText(title + " · " + t("tooltip.loading", "Loading repositories…"))

  var summary = state.behind > 0
    ? plural("tooltip.behind", state.total, "%1 repo · %2 behind", "%1 repos · %2 behind")
        .replace("%1", f(state.total))
        .replace("%2", f(state.behind))
    : plural("tooltip.upToDate", state.total, "%1 repo · up to date", "%1 repos · up to date")
        .replace("%1", f(state.total))

  var parts = [title, summary]
  if (state.errors > 0) {
    parts.push(plural("tooltip.errors", state.errors, "%1 error", "%1 errors").replace("%1", f(state.errors)))
  }
  if (state.lastError) {
    parts.push(state.lastError)
  }
  return plainText(parts.join(" · "))
}

function formatUpdateAllSummary(ok, stdout, stderr, tr, tn, fmt) {
  var t = typeof tr === "function" ? tr : function(_k, fallback) { return fallback }
  var plural = typeof tn === "function" ? tn : function(_k, n, one, other) { return n === 1 ? one : other }
  var f = typeof fmt === "function" ? fmt : function(v) { return String(v) }
  var parsed = parseUpdateAll(stdout)
  if (!parsed) {
    return clampString(t("notify.updateFailed", "Update all failed: %1").replace("%1", String(stderr || "unknown error").replace(/[\r\n\t]+/g, " ").trim()), 200)
  }
  if (parsed.updated === 0 && parsed.failedCount === 0) {
    if (!ok && stderr) {
      return clampString(t("notify.updateFailed", "Update all failed: %1").replace("%1", String(stderr).replace(/[\r\n\t]+/g, " ").trim()), 200)
    }
    return clampString(t("notify.noneBehind", "All repositories are up to date"), 200)
  }
  if (parsed.failedCount > 0) {
    return clampString(
      plural("notify.updatedWithFailures", parsed.updated, "Updated %1 repository · %2 failed", "Updated %1 repositories · %2 failed")
        .replace("%1", f(parsed.updated))
        .replace("%2", f(parsed.failedCount)),
      200
    )
  }
  return clampString(
    plural("notify.updated", parsed.updated, "Updated %1 repository", "Updated %1 repositories")
      .replace("%1", f(parsed.updated)),
    200
  )
}

function notificationBody(value) {
  return plainText(value, 200)
}

if (typeof module !== "undefined") {
  module.exports = {
    clampString: clampString,
    plainText: plainText,
    clampInt: clampInt,
    defaultStatus: defaultStatus,
    parseStatus: parseStatus,
    reposEqual: reposEqual,
    rootsEqual: rootsEqual,
    pruneCollapsedGroups: pruneCollapsedGroups,
    parseDetails: parseDetails,
    parseUpdateAll: parseUpdateAll,
    basename: basename,
    dirname: dirname,
    collapseHome: collapseHome,
    repoHasError: repoHasError,
    repoErrorMessage: repoErrorMessage,
    repoStatusKind: repoStatusKind,
    dirtyBreakdown: dirtyBreakdown,
    formatBadgeCount: formatBadgeCount,
    sortRepos: sortRepos,
    groupRepos: groupRepos,
    flattenGroups: flattenGroups,
    relativeTime: relativeTime,
    tooltipText: tooltipText,
    formatUpdateAllSummary: formatUpdateAllSummary,
    notificationBody: notificationBody
  }
}
