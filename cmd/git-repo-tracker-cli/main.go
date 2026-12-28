// Command git-repo-tracker-cli exposes the repo tracker backend without a GUI.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/laszukdawid/git-repo-tracker/internal/backend"
	"github.com/laszukdawid/git-repo-tracker/internal/config"
	"github.com/laszukdawid/git-repo-tracker/internal/monitor"
	"github.com/laszukdawid/git-repo-tracker/internal/ui/actions"
)

// version is overridden at build time via -ldflags "-X main.version=...".
var version = "dev"

type cliRepo struct {
	monitor.RepoState
	KeepFresh bool `json:"keepFresh"`
}

type statusRoot struct {
	Path      string `json:"path"`
	Expanded  string `json:"expanded"`
	Depth     int    `json:"depth"`
	AutoFetch bool   `json:"autoFetch"`
}

type statusDoc struct {
	GeneratedAt          time.Time    `json:"generatedAt"`
	Total                int          `json:"total"`
	Behind               int          `json:"behind"`
	FetchIntervalMinutes int          `json:"fetchIntervalMinutes,omitempty"`
	LocalRefreshSeconds  int          `json:"localRefreshSeconds,omitempty"`
	ConfigPath           string       `json:"configPath,omitempty"`
	CachePath            string       `json:"cachePath,omitempty"`
	Roots                []statusRoot `json:"roots,omitempty"`
	Repos                []cliRepo    `json:"repos"`
}

type keepFreshDoc struct {
	Path      string `json:"path"`
	KeepFresh bool   `json:"keepFresh"`
}

type updateAllDoc struct {
	Updated int                    `json:"updated"`
	Failed  []monitor.UpdateResult `json:"failed,omitempty"`
}

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}

	switch os.Args[1] {
	case "status":
		status(os.Args[2:])
	case "details":
		details(os.Args[2:])
	case "open":
		openRepo(os.Args[2:])
	case "pull":
		pull(os.Args[2:])
	case "keep-fresh":
		keepFresh(os.Args[2:])
	case "update-all":
		updateAll(os.Args[2:])
	case "-v", "--version", "version":
		fmt.Printf("git-repo-tracker-cli %s\n", version)
	case "-h", "--help", "help":
		usage()
	default:
		fmt.Fprintf(os.Stderr, "git-repo-tracker-cli: unknown command %q\n", os.Args[1])
		usage()
		os.Exit(2)
	}
}

func pull(args []string) {
	fs := flag.NewFlagSet("pull", flag.ExitOnError)
	_ = fs.Parse(args)
	if fs.NArg() != 1 {
		fmt.Fprintln(os.Stderr, "git-repo-tracker-cli: pull requires a repository path")
		os.Exit(2)
	}
	svc := loadService()
	err := svc.Pull(fs.Arg(0))
	svc.Stop()
	if err != nil {
		fatal("pull %s: %v", fs.Arg(0), err)
	}
}

func keepFresh(args []string) {
	fs := flag.NewFlagSet("keep-fresh", flag.ExitOnError)
	jsonOut := fs.Bool("json", false, "print JSON result")
	_ = fs.Parse(args)
	if fs.NArg() != 2 {
		fmt.Fprintln(os.Stderr, "git-repo-tracker-cli: keep-fresh requires <repo-path> <on|off|toggle>")
		os.Exit(2)
	}
	svc := loadService()
	doc, err := applyKeepFresh(svc, fs.Arg(0), fs.Arg(1))
	if err != nil {
		fatal("%v", err)
	}
	if *jsonOut {
		if err := json.NewEncoder(os.Stdout).Encode(doc); err != nil {
			fatal("encode keep-fresh result: %v", err)
		}
		return
	}
	state := "off"
	if doc.KeepFresh {
		state = "on"
	}
	fmt.Printf("%s: keep-fresh %s\n", doc.Path, state)
}

func applyKeepFresh(svc *backend.Service, repoPath, mode string) (keepFreshDoc, error) {
	expanded := config.ExpandPath(repoPath)
	if expanded == "" {
		return keepFreshDoc{}, fmt.Errorf("repository path is empty")
	}
	var enabled bool
	switch strings.ToLower(strings.TrimSpace(mode)) {
	case "on", "true", "1", "enable":
		enabled = true
	case "off", "false", "0", "disable":
		enabled = false
	case "toggle":
		enabled = !svc.Config().KeepFreshRepos()[expanded]
	default:
		return keepFreshDoc{}, fmt.Errorf("invalid keep-fresh mode %q (expected on, off, or toggle)", mode)
	}
	if err := svc.SetKeepFresh(expanded, enabled); err != nil {
		return keepFreshDoc{}, fmt.Errorf("keep-fresh %s: %w", repoPath, err)
	}
	return keepFreshDoc{Path: expanded, KeepFresh: enabled}, nil
}

func details(args []string) {
	fs := flag.NewFlagSet("details", flag.ExitOnError)
	_ = fs.Parse(args)
	if fs.NArg() != 1 {
		fmt.Fprintln(os.Stderr, "git-repo-tracker-cli: details requires a repository path")
		os.Exit(2)
	}
	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	if err := enc.Encode(loadService().Details(fs.Arg(0))); err != nil {
		fatal("encode details: %v", err)
	}
}

func openRepo(args []string) {
	fs := flag.NewFlagSet("open", flag.ExitOnError)
	_ = fs.Parse(args)
	if fs.NArg() != 1 {
		fmt.Fprintln(os.Stderr, "git-repo-tracker-cli: open requires a repository path")
		os.Exit(2)
	}
	svc := loadService()
	action, custom := svc.Config().Click()
	if err := actions.Run(action, custom, fs.Arg(0)); err != nil {
		fatal("open %s: %v", fs.Arg(0), err)
	}
}

func updateAll(args []string) {
	fs := flag.NewFlagSet("update-all", flag.ExitOnError)
	jsonOut := fs.Bool("json", false, "print JSON result")
	_ = fs.Parse(args)

	svc := loadService()
	results := svc.UpdateAll()
	doc := updateAllDoc{}
	for _, result := range results {
		if result.Err != "" {
			doc.Failed = append(doc.Failed, result)
			continue
		}
		doc.Updated++
	}

	if *jsonOut {
		if err := json.NewEncoder(os.Stdout).Encode(doc); err != nil {
			fatal("encode update result: %v", err)
		}
	} else {
		fmt.Printf("updated %d repos\n", doc.Updated)
	}
	for _, result := range doc.Failed {
		fmt.Fprintf(os.Stderr, "pull %s: %s\n", result.Path, result.Err)
	}
	if len(doc.Failed) > 0 {
		os.Exit(1)
	}
}

func status(args []string) {
	fs := flag.NewFlagSet("status", flag.ExitOnError)
	jsonOut := fs.Bool("json", true, "print JSON output")
	refresh := fs.Bool("refresh", false, "scan repos and refresh local status before printing")
	fetch := fs.Bool("fetch", false, "also fetch remotes during --refresh")
	_ = fs.Parse(args)

	svc := loadService()
	if *refresh || *fetch {
		svc.RefreshNow(*fetch)
	}
	doc := buildStatusDoc(svc)

	if *jsonOut {
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		if err := enc.Encode(doc); err != nil {
			fatal("encode status: %v", err)
		}
		return
	}
	fmt.Printf("%d repos · %d behind\n", doc.Total, doc.Behind)
	for _, r := range doc.Repos {
		fmt.Printf("%s\t%s\tbehind=%d\tahead=%d\tdirty=%v\t%s\n", r.Name, r.Branch, r.Behind, r.Ahead, r.Dirty, r.Path)
	}
}

func buildStatusDoc(svc *backend.Service) statusDoc {
	total, behind := svc.Counts()
	snap := svc.Snapshot()
	repos := make([]cliRepo, len(snap))
	for i, r := range snap {
		repos[i] = cliRepo{RepoState: r, KeepFresh: r.KeepFresh}
	}
	cfg := svc.Config()
	rawRoots := cfg.RootList()
	roots := make([]statusRoot, 0, len(rawRoots))
	for _, rt := range rawRoots {
		roots = append(roots, statusRoot{
			Path:      rt.Path,
			Expanded:  config.ExpandPath(rt.Path),
			Depth:     rt.Depth,
			AutoFetch: rt.AutoFetch,
		})
	}
	cacheFile, _ := svc.CachePath()
	return statusDoc{
		GeneratedAt:          time.Now(),
		Total:                total,
		Behind:               behind,
		FetchIntervalMinutes: int(cfg.FetchInterval().Minutes()),
		LocalRefreshSeconds:  int(cfg.LocalRefresh().Seconds()),
		ConfigPath:           cfg.Path(),
		CachePath:            cacheFile,
		Roots:                roots,
		Repos:                repos,
	}
}

func loadService() *backend.Service {
	cfg, err := backend.LoadDefaultConfig()
	if err != nil {
		fatal("%v", err)
	}
	return backend.New(cfg, nil, nil)
}

func usage() {
	fmt.Printf(`git-repo-tracker-cli %s - headless repo tracker backend

Usage:
  git-repo-tracker-cli status [--json] [--refresh] [--fetch]
  git-repo-tracker-cli details <repo-path>
  git-repo-tracker-cli open <repo-path>
  git-repo-tracker-cli pull <repo-path>
  git-repo-tracker-cli keep-fresh [--json] <repo-path> <on|off|toggle>
  git-repo-tracker-cli update-all [--json]
  git-repo-tracker-cli --version
  git-repo-tracker-cli --help

Commands:
  status     Print the current cached repo snapshot. Use --refresh to rescan and
             recompute local status. Add --fetch to refresh remotes too.
  details    Print one repository's path and commit details as JSON.
  open       Run the configured clickAction for one repository.
  pull       Fast-forward one repository.
  keep-fresh Opt a repository into or out of automatic fast-forward pulls.
  update-all Fetch every remote, then fast-forward every repository that is behind origin.
`, version)
}

func fatal(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "git-repo-tracker-cli: "+format+"\n", args...)
	os.Exit(1)
}
