import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const Model = require("./Model.js");

test("plainText neutralizes markup-shaped input and clamps length", () => {
  const payload = '<img src="https://example.invalid/tracker"> & <b>repo</b>\nnext';
  const safe = Model.plainText(payload);
  assert.equal(
    safe,
    "&lt;img src=\"https://example.invalid/tracker\"&gt; &amp; &lt;b&gt;repo&lt;/b&gt; next"
  );
  assert.ok(!safe.includes("<"));
  assert.ok(!safe.includes(">"));

  const longInput = "a".repeat(400);
  const clamped = Model.plainText(longInput, 60);
  assert.equal(clamped.length, 60);
  assert.ok(clamped.endsWith("…"));
});

test("tooltip and notification sinks escape markup from dynamic errors", () => {
  const tip = Model.tooltipText({
    cliInstalled: true,
    loading: false,
    total: 4,
    behind: 1,
    errors: 1,
    lastError: '<a href="https://evil.invalid">click</a> & fail',
  });
  assert.ok(!tip.includes("<a"));
  assert.ok(tip.includes("&lt;a href=\"https://evil.invalid\"&gt;click&lt;/a&gt; &amp; fail"));

  const summary = Model.formatUpdateAllSummary(
    false,
    "",
    '<img src="https://example.invalid/p.png"> auth & denied'
  );
  // Raw summary stays unescaped for Text.PlainText; notificationBody escapes once.
  assert.ok(summary.includes("<img"));
  const body = Model.notificationBody(summary);
  assert.ok(!body.includes("<img"));
  assert.ok(body.includes("&lt;img"));
  assert.ok(!body.includes("&amp;amp;"));
});

test("parseStatus validates payload, computes counts, and preserves keepFresh and roots", () => {
  const raw = JSON.stringify({
    generatedAt: "2026-12-28T10:00:00Z",
    total: 3,
    behind: 1,
    fetchIntervalMinutes: 15,
    localRefreshSeconds: 20,
    configPath: "/home/u/.config/git-repo-tracker/config.yaml",
    cachePath: "/home/u/.cache/git-repo-tracker/state.json",
    roots: [
      { path: "~/projects", expanded: "/home/u/projects", depth: 5, autoFetch: true },
    ],
    repos: [
      { path: "/home/u/projects/a", name: "a", branch: "main", behind: 3, dirty: false, keepFresh: false },
      { path: "/home/u/projects/b", name: "b", branch: "dev", behind: 0, dirty: true, keepFresh: true },
      { path: "/home/u/projects/c", name: "c", branch: "main", behind: 0, fetchErr: "timeout" },
    ],
  });

  const parsed = Model.parseStatus(raw);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.total, 3);
  assert.equal(parsed.behind, 1);
  assert.equal(parsed.dirty, 1);
  assert.equal(parsed.errors, 1);
  assert.equal(parsed.fetchIntervalMinutes, 15);
  assert.equal(parsed.localRefreshSeconds, 20);
  assert.equal(parsed.roots.length, 1);
  assert.equal(parsed.repos[1].keepFresh, true);

  const bad = Model.parseStatus("{not-json");
  assert.equal(bad.ok, false);
});

test("groupRepos respects configured root order, deepest root match, filtering, and sorting", () => {
  const roots = [
    { path: "~/work", expanded: "/home/u/work" },
    { path: "~/projects", expanded: "/home/u/projects" },
    { path: "~/projects/special", expanded: "/home/u/projects/special" },
  ];
  const repos = [
    { path: "/home/u/projects/zeta", name: "zeta", branch: "main", behind: 1, dirty: false },
    { path: "/home/u/projects/alpha", name: "alpha", branch: "feat/x", behind: 4, dirty: true },
    { path: "/home/u/projects/broken", name: "broken", branch: "main", behind: 0, fetchErr: "auth" },
    { path: "/home/u/projects/special/nested", name: "nested", branch: "main", behind: 0 },
    { path: "/home/u/work/app", name: "app", branch: "main", behind: 2 },
    { path: "/home/u/other/misc", name: "misc", branch: "main", behind: 0 },
  ];

  const groups = Model.groupRepos(repos, roots, { homeDir: "/home/u", sortMode: "behind" });
  assert.deepEqual(
    groups.map((g) => g.name),
    ["~/work", "~/projects", "~/projects/special", "~/other"]
  );
  // Error floats first, then highest behind count.
  assert.deepEqual(
    groups[1].repos.map((r) => r.name),
    ["broken", "alpha", "zeta"]
  );

  // Filter behind + query.
  const filtered = Model.groupRepos(repos, roots, {
    homeDir: "/home/u",
    filterMode: "behind",
    query: "feat",
  });
  assert.equal(filtered.length, 1);
  assert.deepEqual(
    filtered[0].repos.map((r) => r.name),
    ["alpha"]
  );

  // Collapse hides group children in flattened row list.
  const rows = Model.flattenGroups(groups, { "~/projects": true });
  assert.ok(!rows.some((r) => r.kind === "repo" && r.groupName === "~/projects"));
  assert.ok(rows.some((r) => r.kind === "group" && r.group.name === "~/projects" && r.collapsed));
});

test("formatUpdateAllSummary handles updated, up-to-date, and partial failures", () => {
  assert.equal(
    Model.formatUpdateAllSummary(true, JSON.stringify({ updated: 1 }), ""),
    "Updated 1 repository"
  );
  assert.equal(
    Model.formatUpdateAllSummary(true, JSON.stringify({ updated: 3 }), ""),
    "Updated 3 repositories"
  );
  assert.equal(
    Model.formatUpdateAllSummary(true, JSON.stringify({ updated: 0 }), ""),
    "All repositories are up to date"
  );
  assert.equal(
    Model.formatUpdateAllSummary(
      false,
      JSON.stringify({ updated: 2, failed: [{ path: "/x", error: "diverged" }] }),
      ""
    ),
    "Updated 2 repositories · 1 failed"
  );
});

test("formatBadgeCount and relativeTime format edge cases cleanly", () => {
  assert.equal(Model.formatBadgeCount(0), "");
  assert.equal(Model.formatBadgeCount(7), "7");
  assert.equal(Model.formatBadgeCount(120), "99+");

  const now = Date.UTC(2026, 11, 28, 12, 0, 0);
  assert.equal(Model.relativeTime("", now), "unknown");
  assert.equal(Model.relativeTime("0001-01-01T00:00:00Z", now), "unknown");
  assert.equal(Model.relativeTime("2026-12-28T11:59:40Z", now), "just now");
  assert.equal(Model.relativeTime("2026-12-28T11:45:00Z", now), "15m ago");
  assert.equal(Model.relativeTime("2026-12-28T09:00:00Z", now), "3h ago");
  assert.equal(Model.relativeTime("2026-12-26T12:00:00Z", now), "2d ago");
  assert.equal(Model.relativeTime("2026-12-01T12:00:00Z", now), "2026-12-01");
});

test("reposEqual and rootsEqual ignore volatile timestamps and detect UI changes", () => {
  const baseA = [
    { path: "/u/p/a", name: "a", branch: "main", upstream: "origin/main", detached: false, ahead: 0, behind: 1, staged: 0, modified: 0, deleted: 0, untracked: 0, linesAdded: 4, linesDeleted: 2, dirty: false, lastLocal: "2026-12-28T10:00:00Z", lastFetch: "2026-12-28T09:00:00Z", err: "", fetchErr: "", keepFresh: false },
  ];
  const baseB = [
    { ...baseA[0], lastLocal: "2026-12-28T10:00:30Z", lastFetch: "2026-12-28T09:30:00Z" },
  ];
  assert.equal(Model.reposEqual(baseA, baseB), true);
  assert.equal(Model.reposEqual(baseA, [{ ...baseB[0], behind: 2 }]), false);
  assert.equal(Model.reposEqual(baseA, [{ ...baseB[0], keepFresh: true }]), false);

  const rootsA = [{ path: "~/p", expanded: "/u/p", depth: 5, autoFetch: true }];
  const rootsB = [{ path: "~/p", expanded: "/u/p", depth: 5, autoFetch: true }];
  assert.equal(Model.rootsEqual(rootsA, rootsB), true);
  assert.equal(Model.rootsEqual(rootsA, [{ ...rootsB[0], autoFetch: false }]), false);
});

test("pruneCollapsedGroups drops vanished groups and false entries", () => {
  const roots = [{ path: "~/projects", expanded: "/home/u/projects" }];
  const repos = [{ path: "/home/u/projects/a", name: "a", branch: "main", behind: 0 }];
  const pruned = Model.pruneCollapsedGroups(
    { "~/projects": true, "~/gone": true, "~/other": false },
    repos,
    roots,
    "/home/u"
  );
  assert.equal(pruned.changed, true);
  assert.deepEqual(pruned.map, { "~/projects": true });

  const unchanged = Model.pruneCollapsedGroups(pruned.map, repos, roots, "/home/u");
  assert.equal(unchanged.changed, false);
  assert.deepEqual(unchanged.map, { "~/projects": true });
});
