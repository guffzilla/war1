//go:build linux || darwin || freebsd

package main

import (
	"os"
	"syscall"
)

func lockPreparation(path string) (func(), error) {
	file, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0600)
	if err != nil {
		return nil, err
	}
	if err = syscall.Flock(int(file.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		file.Close()
		return nil, err
	}
	return func() { _ = file.Close() }, nil
}
func war2RegisteredInstallations() []string { return nil }
