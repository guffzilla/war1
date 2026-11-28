package main

import (
	"fmt"
	"os/exec"
	"syscall"
	"unsafe"
)

func hideChildWindow(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000}
}

// Kill-on-close job ownership prevents orphaned simulations if a desktop
// bridge is forcibly closed. The job handle belongs only to this process.
func ownChildProcess(cmd *exec.Cmd) (func(), error) {
	kernel := syscall.NewLazyDLL("kernel32.dll")
	create := kernel.NewProc("CreateJobObjectW")
	set := kernel.NewProc("SetInformationJobObject")
	assign := kernel.NewProc("AssignProcessToJobObject")
	job, _, e := create.Call(0, 0)
	if job == 0 {
		return nil, fmt.Errorf("create worker job: %w", e)
	}
	closeJob := func() { _ = syscall.CloseHandle(syscall.Handle(job)) }
	type basicLimits struct {
		UserTime, JobTime      int64
		Flags                  uint32
		MinWorking, MaxWorking uintptr
		ActiveProcesses        uint32
		Affinity               uintptr
		Priority, Scheduling   uint32
	}
	type ioCounters struct{ ReadOps, WriteOps, OtherOps, ReadBytes, WriteBytes, OtherBytes uint64 }
	type extendedLimits struct {
		Basic                                          basicLimits
		IO                                             ioCounters
		ProcessMemory, JobMemory, PeakProcess, PeakJob uintptr
	}
	limits := extendedLimits{}
	limits.Basic.Flags = 0x2000
	ok, _, e := set.Call(job, 9, uintptr(unsafe.Pointer(&limits)), unsafe.Sizeof(limits))
	if ok == 0 {
		closeJob()
		return nil, fmt.Errorf("configure worker job: %w", e)
	}
	process, e := syscall.OpenProcess(0x0100|0x0001, false, uint32(cmd.Process.Pid))
	if e != nil {
		closeJob()
		return nil, e
	}
	defer syscall.CloseHandle(process)
	ok, _, e = assign.Call(job, uintptr(process))
	if ok == 0 {
		closeJob()
		return nil, fmt.Errorf("assign worker job: %w", e)
	}
	return closeJob, nil
}
