//go:build linux || darwin || freebsd

package main

import (
	"net"
	"syscall"
)

func enableBroadcast(c *net.UDPConn) error {
	raw, e := c.SyscallConn()
	if e != nil {
		return e
	}
	var option error
	e = raw.Control(func(fd uintptr) { option = syscall.SetsockoptInt(int(fd), syscall.SOL_SOCKET, syscall.SO_BROADCAST, 1) })
	if e != nil {
		return e
	}
	return option
}
