//go:build !windows

package main

import "os/exec"

func hideLocalService(cmd *exec.Cmd) {}
