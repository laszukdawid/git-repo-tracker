package actions

import (
	"errors"
	"reflect"
	"runtime"
	"testing"

	"github.com/laszukdawid/git-repo-tracker/internal/config"
)

func TestCommandLinuxLaunchers(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("linux-specific launcher lookup")
	}

	stubLookPath := func(present map[string]string) func() {
		prev := lookPath
		lookPath = func(file string) (string, error) {
			if p, ok := present[file]; ok {
				return p, nil
			}
			return "", errors.New("not found")
		}
		return func() { lookPath = prev }
	}

	t.Run("terminal prefers omarchy-launch-terminal", func(t *testing.T) {
		defer stubLookPath(map[string]string{
			"omarchy-launch-terminal": "/usr/share/omarchy/bin/omarchy-launch-terminal",
			"xdg-terminal-exec":       "/usr/bin/xdg-terminal-exec",
		})()
		cmd, err := Command(config.ActionTerminal, "", "/tmp/my repo")
		if err != nil {
			t.Fatal(err)
		}
		want := []string{"/usr/share/omarchy/bin/omarchy-launch-terminal", "--dir=/tmp/my repo"}
		if !reflect.DeepEqual(cmd.Args, want) {
			t.Fatalf("Args = %#v, want %#v", cmd.Args, want)
		}
	})

	t.Run("terminal falls back to xdg-terminal-exec", func(t *testing.T) {
		defer stubLookPath(map[string]string{
			"xdg-terminal-exec": "/usr/bin/xdg-terminal-exec",
		})()
		cmd, err := Command(config.ActionTerminal, "", "/tmp/repo")
		if err != nil {
			t.Fatal(err)
		}
		want := []string{"/usr/bin/xdg-terminal-exec", "--dir=/tmp/repo"}
		if !reflect.DeepEqual(cmd.Args, want) {
			t.Fatalf("Args = %#v, want %#v", cmd.Args, want)
		}
	})

	t.Run("terminal falls back to x-terminal-emulator", func(t *testing.T) {
		defer stubLookPath(map[string]string{})()
		cmd, err := Command(config.ActionTerminal, "", "/tmp/repo")
		if err != nil {
			t.Fatal(err)
		}
		want := []string{"x-terminal-emulator", "--working-directory=/tmp/repo"}
		if !reflect.DeepEqual(cmd.Args, want) {
			t.Fatalf("Args = %#v, want %#v", cmd.Args, want)
		}
	})

	t.Run("editor prefers omarchy-launch-editor", func(t *testing.T) {
		defer stubLookPath(map[string]string{
			"omarchy-launch-editor": "/usr/share/omarchy/bin/omarchy-launch-editor",
		})()
		cmd, err := Command(config.ActionEditor, "", "/tmp/repo")
		if err != nil {
			t.Fatal(err)
		}
		want := []string{"/usr/share/omarchy/bin/omarchy-launch-editor", "/tmp/repo"}
		if !reflect.DeepEqual(cmd.Args, want) {
			t.Fatalf("Args = %#v, want %#v", cmd.Args, want)
		}
	})

	t.Run("editor falls back to code", func(t *testing.T) {
		defer stubLookPath(map[string]string{})()
		cmd, err := Command(config.ActionEditor, "", "/tmp/repo")
		if err != nil {
			t.Fatal(err)
		}
		want := []string{"code", "/tmp/repo"}
		if !reflect.DeepEqual(cmd.Args, want) {
			t.Fatalf("Args = %#v, want %#v", cmd.Args, want)
		}
	})
}

func TestCommandCustom(t *testing.T) {
	cmd, err := Command(config.ActionCustom, `zed --new "{path}"`, "/tmp/my repo")
	if err != nil {
		t.Fatal(err)
	}
	want := []string{"zed", "--new", "/tmp/my repo"}
	if !reflect.DeepEqual(cmd.Args, want) {
		t.Fatalf("Args = %#v, want %#v", cmd.Args, want)
	}

	cmd, err = Command(config.ActionCustom, "idea", "/tmp/repo")
	if err != nil {
		t.Fatal(err)
	}
	want = []string{"idea", "/tmp/repo"}
	if !reflect.DeepEqual(cmd.Args, want) {
		t.Fatalf("Args = %#v, want %#v", cmd.Args, want)
	}

	if _, err := Command(config.ActionCustom, "   ", "/tmp/repo"); err == nil {
		t.Fatal("expected error for empty custom command")
	}
}
