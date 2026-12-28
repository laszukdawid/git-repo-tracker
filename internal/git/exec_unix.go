//go:build unix

package git

import (
	"os/exec"
	"syscall"
	"time"
)

const commandWaitDelay = 5 * time.Second

// configureCommand puts git in its own process group so a timeout kills
// grandchildren (ssh, credential helpers) too, and bounds pipe drain time so a
// wedged descendant holding stdio open cannot leak a monitor worker.
func configureCommand(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.WaitDelay = commandWaitDelay
	cmd.Cancel = func() error {
		if cmd.Process == nil {
			return nil
		}
		return syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL)
	}
}
