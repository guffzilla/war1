//go:build linux || darwin || freebsd

package main

import "os/exec"

func hideChildWindow(cmd *exec.Cmd)                 {}
func ownChildProcess(cmd *exec.Cmd) (func(), error) { return func() {}, nil }
