package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const war2ExecutableHash = "1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162"

func war2DataDirectory(input string) (string, error) {
	root, err := filepath.Abs(input)
	if err != nil {
		return "", err
	}
	for _, candidate := range []string{root, filepath.Join(root, "x86", "Data"), filepath.Join(root, "Data")} {
		raw, err := os.ReadFile(filepath.Join(candidate, "Rez", "unitdata.dat"))
		if err == nil && len(raw) == 5948 {
			exe, err := os.ReadFile(filepath.Join(candidate, "..", "Warcraft II.exe"))
			if err != nil {
				continue
			}
			hash := sha256.Sum256(exe)
			if hex.EncodeToString(hash[:]) != war2ExecutableHash {
				return "", errors.New("unsupported Warcraft II executable revision")
			}
			for _, relative := range []string{"Rez/script.bin", "Rez/upgrades.dat", "Art/hd/sprites.json", "Art/bgs/Forest/forest.cv4", "Art/bgs/Iceland/iceland.cv4", "Art/bgs/Swamp/swamp.cv4", "Art/bgs/XSwamp/xswamp.cv4"} {
				info, err := os.Stat(filepath.Join(candidate, filepath.FromSlash(relative)))
				if err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
					return "", fmt.Errorf("incomplete Warcraft II installation: %s", relative)
				}
			}
			return filepath.Clean(candidate), nil
		}
	}
	return "", errors.New("choose the Warcraft II Remastered installation, x86, or Data folder")
}

func runLocateWar2(args []string) error {
	f := flag.NewFlagSet("locate-war2", flag.ContinueOnError)
	candidate := f.String("candidate", "", "optional installation folder")
	if err := f.Parse(args); err != nil {
		return err
	}
	if *candidate != "" {
		data, err := war2DataDirectory(*candidate)
		if err != nil {
			return err
		}
		return json.NewEncoder(os.Stdout).Encode(map[string]string{"data_dir": data})
	}
	exe, _ := os.Executable()
	roots := []string{os.Getenv("WAR2ARENA_DATA"), filepath.Join(filepath.Dir(exe), "Warcraft II Remastered"), filepath.Join(filepath.Dir(exe), "..", "war2arena", "Warcraft II Remastered")}
	roots = append(roots, war2RegisteredInstallations()...)
	for _, base := range []string{os.Getenv("ProgramFiles"), os.Getenv("ProgramFiles(x86)"), `C:\Games`, `D:\Games`, `D:\`} {
		if base != "" {
			roots = append(roots, filepath.Join(base, "Warcraft II Remastered"), filepath.Join(base, "Battle.net", "Warcraft II Remastered"))
		}
	}
	for _, root := range roots {
		if root != "" {
			if data, err := war2DataDirectory(root); err == nil {
				return json.NewEncoder(os.Stdout).Encode(map[string]string{"data_dir": data})
			}
		}
	}
	return errors.New("no compatible Warcraft II Remastered installation found; choose its folder")
}

func preparedWar2(runtimeDir, data string) bool {
	raw, err := os.ReadFile(filepath.Join(runtimeDir, "analysis", "preparation.json"))
	if err != nil {
		return false
	}
	var stamp struct {
		Version          int
		Data, Executable string
		Files            map[string]string
	}
	if json.Unmarshal(raw, &stamp) != nil || stamp.Version != 1 || stamp.Data != data || stamp.Executable != war2ExecutableHash || len(stamp.Files) == 0 {
		return false
	}
	for name, expected := range stamp.Files {
		if !filepath.IsLocal(filepath.FromSlash(name)) {
			return false
		}
		raw, err := os.ReadFile(filepath.Join(runtimeDir, filepath.FromSlash(name)))
		if err != nil {
			return false
		}
		sum := sha256.Sum256(raw)
		if hex.EncodeToString(sum[:]) != expected {
			return false
		}
	}
	return true
}

func runPrepareWar2(ctx context.Context, args []string) error {
	f := flag.NewFlagSet("prepare-war2", flag.ContinueOnError)
	input := f.String("data-dir", "", "installed Remastered data")
	output := f.String("runtime-dir", "", "per-user generated runtime")
	if err := f.Parse(args); err != nil {
		return err
	}
	if *input == "" || *output == "" {
		return errors.New("data-dir and runtime-dir are required")
	}
	data, err := war2DataDirectory(*input)
	if err != nil {
		return err
	}
	runtimeDir, err := filepath.Abs(*output)
	if err != nil {
		return err
	}
	if err = os.MkdirAll(runtimeDir, 0700); err != nil {
		return err
	}
	release, err := lockPreparation(filepath.Join(runtimeDir, "prepare.lock"))
	if err != nil {
		return errors.New("another Arena process is preparing this installation; retry when it finishes")
	}
	defer release()
	if preparedWar2(runtimeDir, data) {
		return json.NewEncoder(os.Stdout).Encode(map[string]string{"data_dir": data, "runtime_dir": runtimeDir})
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	base := filepath.Dir(exe)
	python := filepath.Join(base, "runtime-python", "python.exe")
	if info, e := os.Stat(python); e != nil || !info.Mode().IsRegular() {
		return errors.New("offline preparation runtime is missing; rebuild or reinstall Warcraft Arena")
	}
	staging, err := os.MkdirTemp(runtimeDir, ".preparing-")
	if err != nil {
		return err
	}
	// This path is created directly beneath runtimeDir and never supplied by maps.
	if filepath.Dir(staging) != runtimeDir {
		return errors.New("invalid preparation directory")
	}
	defer os.RemoveAll(staging)
	deadline, cancel := context.WithTimeout(ctx, 15*time.Minute)
	defer cancel()
	log, err := os.Create(filepath.Join(runtimeDir, "preparation.log"))
	if err != nil {
		return err
	}
	defer log.Close()
	for _, name := range []string{"prepare_terrain.py", "prepare_units.py"} {
		script := filepath.Join(base, "preparation", "warcraft2", name)
		cmd := exec.CommandContext(deadline, python, "-I", script, "--data-dir", data, "--runtime-dir", staging)
		cmd.Dir = base
		hideChildWindow(cmd)
		cmd.Stdout, cmd.Stderr = log, log
		if err = cmd.Start(); err != nil {
			return err
		}
		closeJob, jobErr := ownChildProcess(cmd)
		if jobErr != nil {
			_ = cmd.Process.Kill()
			_ = cmd.Wait()
			return jobErr
		}
		err = cmd.Wait()
		closeJob()
		if err != nil {
			return fmt.Errorf("could not prepare Warcraft II content (%s); see preparation.log: %w", name, err)
		}
	}
	files := map[string]string{}
	err = filepath.WalkDir(filepath.Join(staging, "analysis"), func(path string, entry os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			return nil
		}
		raw, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		hash := sha256.Sum256(raw)
		relative, _ := filepath.Rel(staging, path)
		files[filepath.ToSlash(relative)] = hex.EncodeToString(hash[:])
		return nil
	})
	if err != nil {
		return err
	}
	if len(files) < 30 {
		return errors.New("preparation produced incomplete runtime content")
	}
	if err = os.MkdirAll(filepath.Join(runtimeDir, "analysis"), 0700); err != nil {
		return err
	}
	for _, name := range []string{"terrain", "units"} {
		target := filepath.Join(runtimeDir, "analysis", name)
		if _, err = os.Stat(target); err == nil {
			// Preserve old generated content for rollback; never remove game/user saves.
			backup := target + ".previous-" + time.Now().UTC().Format("20060102T150405.000000000")
			if err = os.Rename(target, backup); err != nil {
				return err
			}
		}
		if err = os.Rename(filepath.Join(staging, "analysis", name), target); err != nil {
			return err
		}
	}
	stamp := struct {
		Version          int
		Data, Executable string
		Files            map[string]string
	}{1, data, war2ExecutableHash, files}
	raw, _ := json.Marshal(stamp)
	temporary := filepath.Join(runtimeDir, "analysis", "preparation.json.part")
	if err = os.WriteFile(temporary, raw, 0600); err != nil {
		return err
	}
	if err = os.Rename(temporary, strings.TrimSuffix(temporary, ".part")); err != nil {
		return err
	}
	return json.NewEncoder(os.Stdout).Encode(map[string]string{"data_dir": data, "runtime_dir": runtimeDir})
}
