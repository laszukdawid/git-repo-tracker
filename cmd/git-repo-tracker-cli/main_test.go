package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"testing"

	"github.com/laszukdawid/git-repo-tracker/internal/backend"
	"github.com/laszukdawid/git-repo-tracker/internal/config"
)

func TestStatusDocAndKeepFresh(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("git not available")
	}
	t.Setenv("GIT_CONFIG_GLOBAL", os.DevNull)
	t.Setenv("GIT_CONFIG_SYSTEM", os.DevNull)
	t.Setenv("GIT_AUTHOR_NAME", "test")
	t.Setenv("GIT_AUTHOR_EMAIL", "test@example.com")
	t.Setenv("GIT_COMMITTER_NAME", "test")
	t.Setenv("GIT_COMMITTER_EMAIL", "test@example.com")

	base := t.TempDir()
	root := filepath.Join(base, "projects")
	repo := filepath.Join(root, "alpha")
	if err := os.MkdirAll(repo, 0o755); err != nil {
		t.Fatal(err)
	}
	runGit := func(args ...string) {
		t.Helper()
		cmd := exec.Command("git", args...)
		cmd.Dir = repo
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v\n%s", args, err, out)
		}
	}
	runGit("init", "-b", "main")
	if err := os.WriteFile(filepath.Join(repo, "README.md"), []byte("hi\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	runGit("add", ".")
	runGit("commit", "-m", "initial")

	cfgPath := filepath.Join(base, "config.yaml")
	cachePath := filepath.Join(base, "state.json")
	t.Setenv("GIT_REPO_TRACKER_CONFIG", cfgPath)
	t.Setenv("GIT_REPO_TRACKER_CACHE", cachePath)

	cfg, err := config.Load(cfgPath)
	if err != nil {
		t.Fatal(err)
	}
	if err := cfg.SetRoots([]config.Root{{Path: root, Depth: 3, AutoFetch: false}}); err != nil {
		t.Fatal(err)
	}

	svc := backend.New(cfg, nil, nil)
	svc.RefreshNow(false)

	doc := buildStatusDoc(svc)
	if doc.Total != 1 || doc.Behind != 0 {
		t.Fatalf("counts = %d/%d, want 1/0", doc.Total, doc.Behind)
	}
	if doc.ConfigPath != cfgPath || doc.CachePath != cachePath {
		t.Fatalf("paths = %q/%q, want %q/%q", doc.ConfigPath, doc.CachePath, cfgPath, cachePath)
	}
	if len(doc.Roots) != 1 || doc.Roots[0].Expanded != root {
		t.Fatalf("roots = %+v, want expanded %q", doc.Roots, root)
	}
	if len(doc.Repos) != 1 || doc.Repos[0].KeepFresh {
		t.Fatalf("repos = %+v, want single repo with keepFresh=false", doc.Repos)
	}

	res, err := applyKeepFresh(svc, repo, "on")
	if err != nil {
		t.Fatalf("applyKeepFresh on: %v", err)
	}
	if !res.KeepFresh || res.Path != repo {
		t.Fatalf("keepFresh result = %+v, want path=%q keepFresh=true", res, repo)
	}

	raw, err := json.Marshal(buildStatusDoc(svc))
	if err != nil {
		t.Fatal(err)
	}
	var parsed map[string]any
	if err := json.Unmarshal(raw, &parsed); err != nil {
		t.Fatal(err)
	}
	repos := parsed["repos"].([]any)
	first := repos[0].(map[string]any)
	if got, ok := first["keepFresh"].(bool); !ok || !got {
		t.Fatalf("serialized keepFresh = %v (present=%v), want true", first["keepFresh"], ok)
	}

	res, err = applyKeepFresh(svc, repo, "toggle")
	if err != nil {
		t.Fatalf("applyKeepFresh toggle: %v", err)
	}
	if res.KeepFresh {
		t.Fatal("expected toggle to turn keepFresh off")
	}

	if _, err := applyKeepFresh(svc, repo, "invalid"); err == nil {
		t.Fatal("expected error for invalid keep-fresh mode")
	}
}
