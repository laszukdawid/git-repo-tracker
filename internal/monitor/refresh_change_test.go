package monitor

import (
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/laszukdawid/git-repo-tracker/internal/config"
)

func TestUnchangedRefreshSkipsNotifyAndPersist(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("git not available")
	}
	t.Setenv("GIT_CONFIG_GLOBAL", os.DevNull)
	t.Setenv("GIT_CONFIG_SYSTEM", os.DevNull)
	t.Setenv("GIT_AUTHOR_NAME", "test")
	t.Setenv("GIT_AUTHOR_EMAIL", "test@example.com")
	t.Setenv("GIT_COMMITTER_NAME", "test")
	t.Setenv("GIT_COMMITTER_EMAIL", "test@example.com")

	cacheFile := filepath.Join(t.TempDir(), "state.json")
	t.Setenv("GIT_REPO_TRACKER_CACHE", cacheFile)

	root := t.TempDir()
	repo := filepath.Join(root, "alpha")
	runGit := func(dir string, args ...string) {
		t.Helper()
		cmd := exec.Command("git", args...)
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v\n%s", args, err, out)
		}
	}
	runGit(root, "init", "-b", "main", repo)
	if err := os.WriteFile(filepath.Join(repo, "f.txt"), []byte("a\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	runGit(repo, "add", ".")
	runGit(repo, "commit", "-m", "init")

	mgr := New(&config.Config{
		Roots: []config.Root{{Path: root, Depth: 1}},
	}, nil, nil)

	// Initial pass discovers the repo, notifies, and writes the cache.
	mgr.RefreshNow(false)
	select {
	case <-mgr.notifyC:
	default:
		t.Fatal("initial refresh did not trigger notify")
	}
	info1, err := os.Stat(cacheFile)
	if err != nil {
		t.Fatalf("expected cache file after initial refresh: %v", err)
	}

	// Shift mtime back so a redundant rewrite is unambiguously detectable.
	past := info1.ModTime().Add(-2 * time.Second)
	if err := os.Chtimes(cacheFile, past, past); err != nil {
		t.Fatal(err)
	}

	// Second pass with no repo changes must neither notify nor rewrite cache.
	mgr.RefreshNow(false)
	select {
	case <-mgr.notifyC:
		t.Fatal("unchanged refresh unexpectedly triggered notify")
	default:
	}
	info2, err := os.Stat(cacheFile)
	if err != nil {
		t.Fatal(err)
	}
	if !info2.ModTime().Equal(past) {
		t.Fatalf("unchanged refresh rewrote cache file (mtime %v != %v)", info2.ModTime(), past)
	}

	// Modifying the working tree must trigger both notify and cache persistence.
	if err := os.WriteFile(filepath.Join(repo, "f.txt"), []byte("b\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	mgr.RefreshNow(false)
	select {
	case <-mgr.notifyC:
	default:
		t.Fatal("changed refresh did not trigger notify")
	}
	info3, err := os.Stat(cacheFile)
	if err != nil {
		t.Fatal(err)
	}
	if info3.ModTime().Equal(past) {
		t.Fatal("changed refresh did not persist cache file")
	}
}
