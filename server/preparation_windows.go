package main

import (
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

func lockPreparation(path string) (func(), error) {
	name, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return nil, err
	}
	handle, err := windows.CreateFile(name, windows.GENERIC_READ|windows.GENERIC_WRITE, 0, nil, windows.OPEN_ALWAYS, windows.FILE_ATTRIBUTE_NORMAL, 0)
	if err != nil {
		return nil, err
	}
	return func() { _ = windows.CloseHandle(handle) }, nil
}
func war2RegisteredInstallations() []string {
	paths := []string{}
	for _, root := range []registry.Key{registry.LOCAL_MACHINE, registry.CURRENT_USER} {
		for _, view := range []uint32{registry.WOW64_32KEY, registry.WOW64_64KEY} {
			base, err := registry.OpenKey(root, `SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall`, registry.READ|view)
			if err != nil {
				continue
			}
			names, _ := base.ReadSubKeyNames(-1)
			for _, name := range names {
				key, err := registry.OpenKey(base, name, registry.READ|view)
				if err != nil {
					continue
				}
				display, _, _ := key.GetStringValue("DisplayName")
				if display == "Warcraft II Remastered" {
					path, _, err := key.GetStringValue("InstallLocation")
					if err == nil && path != "" {
						paths = append(paths, path)
					}
				}
				key.Close()
			}
			base.Close()
		}
	}
	return paths
}
